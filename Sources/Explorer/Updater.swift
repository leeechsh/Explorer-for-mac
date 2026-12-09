import AppKit
import CryptoKit
import ExplorerCore
import Security

/// Downloads the zip for this Mac from a GitHub release, swaps the app and reopens it.
/// 1. Downloads the zip and SHA256SUMS.txt and verifies the checksum.
/// 2. Extracts it to a temporary folder and checks the bundle ID, version and code signature. If the current app is signed with a certificate,
///    the new app must be signed with the same certificate (it must satisfy the current app's designated requirement).
/// 3. Launches a small shell script that waits for the app to exit, swaps the bundle and reopens it, then quits the app.
///    If the swap fails, the original app is put back.
@MainActor
final class Updater {
    enum Failure: LocalizedError {
        case checksumMismatch
        case invalidApp
        case differentSigner
        case download(Error)
        case install(String)

        var errorDescription: String? {
            switch self {
            case .checksumMismatch: return L("The downloaded file doesn’t match the release checksum.")
            case .invalidApp: return L("The downloaded app isn’t valid.")
            case .differentSigner: return L("The new version isn’t signed with the same certificate as this app.")
            case .download(let error): return error.localizedDescription
            case .install(let message): return message
            }
        }
    }

    private let release: UpdateCheck.Release
    private let files: (archive: URL, checksums: URL)
    private var task: Task<Void, Never>?
    private var panel: NSPanel?
    /// Called when canceled or failed and the app keeps running.
    var onFinish: (() -> Void)?

    init?(release: UpdateCheck.Release) {
        guard let files = release.updateFiles() else { return nil }
        self.release = release
        self.files = files
    }

    /// Shows the progress window and starts the update. On failure, reports it and offers to open the release page.
    func start() {
        showPanel()
        task = Task { @MainActor [self] in
            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("ExplorerUpdate-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                let newApp = try await prepare(in: work)
                try Task.checkCancellation()
                try launchInstaller(newApp: newApp, work: work)
                closePanel()
                NSApp.terminate(nil)
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: work)
                closePanel()
                onFinish?()
            } catch {
                try? FileManager.default.removeItem(at: work)
                closePanel()
                if (error as? URLError)?.code != .cancelled { fail(error) }
                onFinish?()
            }
        }
    }

    private func prepare(in work: URL) async throws -> URL {
        let archiveName = files.archive.lastPathComponent
        let sums = try await download(files.checksums, to: work.appendingPathComponent(UpdateCheck.checksumsName))
        let archive = try await download(files.archive, to: work.appendingPathComponent(archiveName))
        guard let text = try? String(contentsOf: sums, encoding: .utf8),
              let expected = UpdateCheck.checksum(for: archiveName, in: text),
              try sha256(of: archive) == expected else { throw Failure.checksumMismatch }

        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        try await run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path])
        let app = unpacked.appendingPathComponent("Explorer.app", isDirectory: true)
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == release.version
        else { throw Failure.invalidApp }
        do {
            try await run("/usr/bin/codesign", ["--verify", "--strict", app.path])
        } catch {
            throw Failure.invalidApp
        }
        guard Self.hasSameSigner(current: Bundle.main.bundleURL, new: app) else { throw Failure.differentSigner }
        return app
    }

    private func download(_ url: URL, to destination: URL) async throws -> URL {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        request.setValue("ExplorerForMac/\(version)", forHTTPHeaderField: "User-Agent")
        do {
            let (temporary, response) = try await URLSession.shared.download(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            return destination
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Failure.download(error)
        }
    }

    /// Whether the new app satisfies the current app's designated requirement (bundle ID and signing certificate).
    /// An ad hoc signed current app has no certificate to compare, so it passes: its requirement is a binary hash
    /// that no new version could satisfy. The checksum and codesign checks have already run in this case too.
    nonisolated static func hasSameSigner(current: URL, new: URL) -> Bool {
        var currentCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(current as CFURL, [], &currentCode) == errSecSuccess,
              let currentCode else { return false }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(currentCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess else { return false }
        let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        if certificates.isEmpty { return true }
        var requirement: SecRequirement?
        var newCode: SecStaticCode?
        guard SecCodeCopyDesignatedRequirement(currentCode, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(new as CFURL, [], &newCode) == errSecSuccess, let newCode else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(newCode, flags, requirement) == errSecSuccess
    }

    private nonisolated func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Runs an external tool in the background. A nonzero exit code is an error.
    private func run(_ tool: String, _ arguments: [String]) async throws {
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard status == 0 else {
            throw Failure.install(L("The update couldn’t be installed.") + " (\((tool as NSString).lastPathComponent) \(status))")
        }
    }

    /// Launches the script that swaps the bundle and reopens the app after it exits. The script outlives the app.
    private func launchInstaller(newApp: URL, work: URL) throws {
        let target = Bundle.main.bundleURL.standardizedFileURL.path
        let script = work.appendingPathComponent("install.sh")
        try Self.installScript.write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), target, newApp.path, work.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// $1 app PID, $2 bundle to replace, $3 new bundle, $4 work folder to delete.
    /// If the app does not exit within 30 seconds, nothing changes. If the new bundle cannot be put in place, the original is restored.
    static let installScript = """
    #!/bin/sh
    pid="$1"; target="$2"; new="$3"; work="$4"
    i=0
    while kill -0 "$pid" 2>/dev/null; do
        sleep 0.2; i=$((i + 1))
        if [ "$i" -gt 150 ]; then rm -rf "$work"; exit 1; fi
    done
    backup="$target.update-old"
    rm -rf "$backup"
    if mv "$target" "$backup"; then
        if mv "$new" "$target"; then
            rm -rf "$backup"
        else
            rm -rf "$target"
            mv "$backup" "$target"
        fi
    fi
    xattr -dr com.apple.quarantine "$target" 2>/dev/null
    rm -rf "$work"
    open "$target"
    """

    // MARK: Progress window

    private func showPanel() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 120),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = L("Downloading Update…")
        panel.isReleasedWhenClosed = false
        let label = UI.label(L("Downloading and checking Explorer %@.", release.version), size: Theme.Font.body)
        let bar = NSProgressIndicator()
        bar.isIndeterminate = true
        bar.style = .bar
        bar.startAnimation(nil)
        let cancel = NSButton(title: L("Cancel"), target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let stack = NSStackView(views: [label, bar, cancel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 16, right: 20)
        bar.widthAnchor.constraint(equalToConstant: 320).isActive = true
        cancel.setContentHuggingPriority(.required, for: .horizontal)
        stack.setCustomSpacing(16, after: bar)
        panel.contentView = stack
        panel.center()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    @objc private func cancel(_ sender: Any?) {
        task?.cancel()
    }

    private func closePanel() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func fail(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("The update couldn’t be installed.")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: L("Open Release Page"))
        alert.addButton(withTitle: L("OK"))
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
    }
}
