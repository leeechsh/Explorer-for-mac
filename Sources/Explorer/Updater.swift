import AppKit
import CryptoKit
import ExplorerCore
import Security

/// GitHub 릴리스에서 이 Mac 에 맞는 zip 을 받아 앱을 바꿔 끼우고 다시 연다.
/// 1. zip 과 SHA256SUMS.txt 를 받아 체크섬을 맞춰 본다.
/// 2. 임시 폴더에 풀고, 번들 ID·버전·코드 서명을 확인한다. 지금 앱이 인증서로 서명돼 있으면
///    새 앱도 같은 인증서로 서명돼 있어야 한다 (지금 앱의 지정 요구 사항을 만족해야 한다).
/// 3. 앱이 끝나기를 기다렸다가 번들을 바꾸고 다시 여는 작은 셸 스크립트를 띄운 뒤 앱을 끝낸다.
///    바꾸다 실패하면 원래 앱을 되돌려 놓는다.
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
            case .checksumMismatch: return L("내려받은 파일이 릴리스의 체크섬과 맞지 않습니다.")
            case .invalidApp: return L("내려받은 앱이 올바르지 않습니다.")
            case .differentSigner: return L("새 버전이 지금 앱과 같은 인증서로 서명되어 있지 않습니다.")
            case .download(let error): return error.localizedDescription
            case .install(let message): return message
            }
        }
    }

    private let release: UpdateCheck.Release
    private let files: (archive: URL, checksums: URL)
    private var task: Task<Void, Never>?
    private var panel: NSPanel?
    /// 취소하거나 실패해 앱을 계속 쓰게 될 때 부른다.
    var onFinish: (() -> Void)?

    init?(release: UpdateCheck.Release) {
        guard let files = release.updateFiles() else { return nil }
        self.release = release
        self.files = files
    }

    /// 진행 창을 띄우고 업데이트를 시작한다. 실패하면 알리고 릴리스 페이지를 열 수 있게 한다.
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

    /// 새 앱이 지금 앱의 지정 요구 사항(번들 ID 와 서명 인증서)을 만족하는가.
    /// 지금 앱이 ad-hoc 서명이면 비교할 인증서가 없어 통과시킨다. 그 요구 사항은 바이너리 해시라
    /// 어떤 새 버전도 만족할 수 없기 때문이다. 이 경우에도 체크섬과 codesign 확인은 이미 거쳤다.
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

    /// 외부 도구를 백그라운드에서 돌린다. 0 이 아닌 코드로 끝나면 오류다.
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
            throw Failure.install(L("업데이트를 설치할 수 없습니다.") + " (\((tool as NSString).lastPathComponent) \(status))")
        }
    }

    /// 앱이 끝난 뒤 번들을 바꾸고 다시 여는 스크립트를 띄운다. 스크립트는 앱보다 오래 산다.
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

    /// $1 앱 PID, $2 바꿀 번들, $3 새 번들, $4 지울 작업 폴더.
    /// 앱이 30초 안에 끝나지 않으면 아무것도 바꾸지 않는다. 새 번들을 넣지 못하면 원래 번들을 되돌린다.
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

    // MARK: 진행 창

    private func showPanel() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 120),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = L("업데이트를 내려받는 중…")
        panel.isReleasedWhenClosed = false
        let label = UI.label(L("탐색기 %@ 을(를) 내려받고 확인하는 중입니다.", release.version), size: Theme.Font.body)
        let bar = NSProgressIndicator()
        bar.isIndeterminate = true
        bar.style = .bar
        bar.startAnimation(nil)
        let cancel = NSButton(title: L("취소"), target: self, action: #selector(cancel(_:)))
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
        alert.messageText = L("업데이트를 설치할 수 없습니다.")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: L("릴리스 페이지 열기"))
        alert.addButton(withTitle: L("확인"))
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
    }
}
