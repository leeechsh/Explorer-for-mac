import AppKit
import ExplorerCore

/// Network locations: saved SMB, NFS and SSHFS shares, mounted and unmounted through the ExplorerMountWorker helper.
/// Nothing here runs until a network location is used: there are no observers, timers or background work,
/// and the saved list is read on first use. Each operation runs in its own helper process, so a slow or stuck
/// server never blocks the app, and a failed mount can't take Explorer down with it.
@MainActor
final class NetworkLocations {
    static let shared = NetworkLocations()

    /// Posted when the list, a location's busy state or its last error changes.
    static let changed = Notification.Name("ExplorerNetworkLocationsChanged")

    private(set) lazy var store = NetworkShareStore(fileURL: NetworkShareStore.defaultFileURL)
    let sessions = NetworkShareStore.defaultSessions

    /// Locations with an operation queued or running: true while connecting, false while disconnecting.
    private(set) var busy: [UUID: Bool] = [:]
    /// The last failure per location, as text for the user. Cleared when an operation on it succeeds.
    private(set) var errors: [UUID: String] = [:]

    /// Operations run one at a time, in the order asked.
    private var queue: Task<Void, Never>?

    private init() {}

    var shares: [NetworkShare] { store.shares }

    /// Each location's state, from one read of the kernel's mount table. Never touches the shares themselves.
    func states() -> [UUID: NetworkShareState] {
        let mounts = VolumeLister.mounts()
        return Dictionary(uniqueKeysWithValues: shares.map { ($0.id, $0.state(in: mounts, sessions: sessions)) })
    }

    func save(_ shares: [NetworkShare]) throws {
        try store.save(shares)
        pruneErrors()
        NotificationCenter.default.post(name: Self.changed, object: self)
    }

    /// Adds locations whose folders aren't used yet. Returns how many were added.
    func add(_ imported: [NetworkShare]) throws -> Int {
        let added = try store.add(imported)
        if added > 0 { NotificationCenter.default.post(name: Self.changed, object: self) }
        return added
    }

    /// Connects or disconnects locations one after another. Ones already busy are skipped.
    /// A failure is kept for that location and the rest still run. Pass a group's locations in its order to connect,
    /// and reversed to disconnect, so folders that others mount inside come and go in the right order.
    /// `completion` gets the failures, by location, once all of these have run.
    func perform(_ shares: [NetworkShare], connect: Bool, interactive: Bool = true,
                 completion: (@MainActor ([UUID: String]) -> Void)? = nil) {
        let todo = shares.filter { busy[$0.id] == nil }
        guard !todo.isEmpty else { completion?([:]); return }
        for share in todo { busy[share.id] = connect }
        NotificationCenter.default.post(name: Self.changed, object: self)
        let previous = queue
        let sessionsPath = sessions.directory.path
        queue = Task { [weak self] in
            await previous?.value
            var failures: [UUID: String] = [:]
            for share in todo {
                let request = NetworkMountRequest(operation: connect ? .mount : .unmount, share: share,
                                                  interactive: interactive, sessionsDirectory: sessionsPath)
                let reply = await Self.runHelper(request)
                guard let self else { return }
                self.busy[share.id] = nil
                self.errors[share.id] = reply.failure.map { $0.text(detail: reply.detail) }
                if let error = self.errors[share.id] { failures[share.id] = error }
                NotificationCenter.default.post(name: Self.changed, object: self)
            }
            completion?(failures)
        }
    }

    /// Locations in the same group, in saved order.
    func group(_ name: String) -> [NetworkShare] { shares.filter { $0.group == name } }

    /// Forgets the last error of locations that no longer exist.
    private func pruneErrors() {
        let ids = Set(shares.map(\.id))
        errors = errors.filter { ids.contains($0.key) }
    }

    // MARK: Helper

    /// Explorer.app/Contents/Helpers/ExplorerMountWorker, or next to the executable in a development build.
    nonisolated static var helperURL: URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ExplorerMountWorker")
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("ExplorerMountWorker")
        return [bundled, sibling].compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// Longest a helper may run. It has its own limits; this only catches one that never returns.
    nonisolated static let helperTimeout: TimeInterval = 240

    /// Runs one helper process off the main thread and decodes its answer.
    nonisolated static func runHelper(_ request: NetworkMountRequest, helper: URL? = helperURL) async -> NetworkMountReply {
        guard let helper, let input = try? JSONEncoder().encode(request) else {
            return NetworkMountReply(failure: .helperFailed)
        }
        return await Task.detached(priority: .userInitiated) { () -> NetworkMountReply in
            let process = Process()
            process.executableURL = helper
            let stdin = Pipe(), stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch {
                return NetworkMountReply(failure: .helperFailed, detail: error.localizedDescription)
            }
            let started = Date()
            let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + helperTimeout, execute: watchdog)
            try? stdin.fileHandleForWriting.write(contentsOf: input)
            try? stdin.fileHandleForWriting.close()
            let output = (try? stdout.fileHandleForReading.readToEnd()) ?? Data()
            process.waitUntilExit()
            watchdog.cancel()
            if process.terminationReason == .uncaughtSignal {
                let stopped = Date().timeIntervalSince(started) >= helperTimeout
                return NetworkMountReply(failure: stopped ? .timedOut : .helperFailed)
            }
            return (try? JSONDecoder().decode(NetworkMountReply.self, from: output))
                ?? NetworkMountReply(failure: .helperFailed, detail: String(decoding: output.prefix(500), as: UTF8.self))
        }.value
    }
}
