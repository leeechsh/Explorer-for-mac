import Foundation
import Darwin

public struct OperationProgressSnapshot: Sendable, Equatable {
    /// File count counted up front. Directories are not counted; a symbolic link counts as one item.
    public var totalItems: Int
    /// Files finished, including skipped files.
    public var completedItems: Int
    public var totalBytes: Int64
    /// Logical bytes processed, including rename moves and skipped files.
    public var completedBytes: Int64
    public var currentName: String
    /// The current file is only in the cloud and is being downloaded before it can be copied.
    public var isDownloading: Bool

    public init(totalItems: Int, completedItems: Int, totalBytes: Int64,
                completedBytes: Int64, currentName: String, isDownloading: Bool = false) {
        self.totalItems = totalItems
        self.completedItems = completedItems
        self.totalBytes = totalBytes
        self.completedBytes = completedBytes
        self.currentName = currentName
        self.isDownloading = isDownloading
    }
}

/// Use one per batch. cancel and isCancelled can be used from any thread.
/// onUpdate is called synchronously on the thread running the operation (possibly a background thread).
/// UI updates must be sent to the main thread. Intermediate updates are coalesced at 0.1 s intervals;
/// start, first byte and successful completion are delivered at once. Rollback after cancel or failure does not rewind progress.
public final class OperationProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private let onUpdate: @Sendable (OperationProgressSnapshot) -> Void

    public init(onUpdate: @escaping @Sendable (OperationProgressSnapshot) -> Void) {
        self.onUpdate = onUpdate
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    fileprivate func publish(_ snapshot: OperationProgressSnapshot) { onUpdate(snapshot) }
}

/// Mutable accounting belongs to the operation's thread, independently of the cancellation lock.
final class OperationProgressSession {
    struct Work {
        var items = 0
        var bytes: Int64 = 0
        mutating func add(_ other: Work) { items += other.items; bytes += other.bytes }
    }

    let progress: OperationProgress
    private var inventory: [String: Work] = [:]
    private var sourceDevices: [String: dev_t] = [:]
    /// Online-only files found while counting. Empty for anything outside cloud drives.
    private var placeholders: Set<String> = []
    private var destinationDevices: [String: dev_t] = [:]
    private(set) var snapshot = OperationProgressSnapshot(totalItems: 0, completedItems: 0,
                                                         totalBytes: 0, completedBytes: 0, currentName: "")
    private var lastUpdate = -Double.infinity
    private var sentBytes = false

    init(_ progress: OperationProgress, sources: [URL]) throws {
        self.progress = progress
        var total = Work()
        for source in sources { total.add(try count(source)) }
        snapshot.totalItems = total.items
        snapshot.totalBytes = total.bytes
        publish(force: true)
        try checkCancellation()
    }

    func checkCancellation() throws {
        if progress.isCancelled { throw FileOperationError.cancelled }
    }

    func work(for source: URL) -> Work { inventory[source.standardizedFileURL.path] ?? Work() }

    /// Reuse the preflight lstat device and inspect each destination directory only once.
    /// lstat also ensures that moving a symlink compares the link's volume, not its target's.
    func isSameVolume(_ source: URL, toDirectory directory: URL) -> Bool {
        guard let sourceDevice = sourceDevices[source.standardizedFileURL.path] else { return false }
        let path = directory.path
        if let device = destinationDevices[path] { return sourceDevice == device }
        var info = stat()
        guard stat(path, &info) == 0 else { return false }
        destinationDevices[path] = info.st_dev
        return sourceDevice == info.st_dev
    }

    func begin(_ source: URL) throws {
        try checkCancellation()
        snapshot.currentName = source.lastPathComponent
        publish()
        try checkCancellation()
    }

    func complete(_ source: URL) throws {
        let work = work(for: source)
        update(items: snapshot.completedItems + work.items, bytes: snapshot.completedBytes + work.bytes,
               name: source.lastPathComponent)
        try checkCancellation()
    }

    func update(items: Int, bytes: Int64, name: String) {
        snapshot.completedItems = min(snapshot.totalItems, max(snapshot.completedItems, items))
        snapshot.completedBytes = min(snapshot.totalBytes, max(snapshot.completedBytes, bytes))
        snapshot.currentName = name
        let firstBytes = !sentBytes && snapshot.completedBytes > 0
        if firstBytes { sentBytes = true }
        publish(force: firstBytes)
    }

    func finish() throws {
        try checkCancellation()
        snapshot.completedItems = snapshot.totalItems
        snapshot.completedBytes = snapshot.totalBytes
        publish(force: true)
        try checkCancellation()
    }

    private func publish(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastUpdate >= 0.1 else { return }
        lastUpdate = now
        progress.publish(snapshot)
    }

    private func count(_ url: URL) throws -> Work {
        try checkCancellation()
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: url.path])
        }
        var work = Work()
        if info.st_mode & S_IFMT == S_IFDIR {
            for name in try FileManager.default.contentsOfDirectory(atPath: url.path) {
                work.add(try count(url.appendingPathComponent(name)))
            }
        } else {
            work = Work(items: 1, bytes: max(0, Int64(info.st_size)))
        }
        let path = url.standardizedFileURL.path
        if info.st_mode & S_IFMT == S_IFREG, info.st_flags & CloudStatusReader.datalessFlag != 0 { placeholders.insert(path) }
        inventory[path] = work
        sourceDevices[path] = info.st_dev
        return work
    }

    /// Downloads the file first if it is online only, so the wait is shown as a download and can be canceled at once.
    private func downloadIfNeeded(_ url: URL) throws {
        guard !placeholders.isEmpty, placeholders.remove(url.standardizedFileURL.path) != nil else { return }
        snapshot.currentName = url.lastPathComponent
        snapshot.isDownloading = true
        publish(force: true)
        defer {
            snapshot.isDownloading = false
            publish(force: true)
        }
        // Nearly all the time goes into the download, so its bytes count as the file's progress. Writing the copy never lowers it.
        let base = snapshot.completedBytes
        let size = Double(work(for: url).bytes)
        try CloudActions.download(url, isCancelled: { progress.isCancelled }, onProgress: { fraction in
            update(items: snapshot.completedItems, bytes: base + Int64(size * fraction), name: url.lastPathComponent)
        })
    }

    /// Copy into private staging. Never use COPYFILE_MOVE: originals must survive cancellation.
    func copy(_ source: URL, to target: URL) throws {
        try begin(source)
        try downloadIfNeeded(source)
        guard let state = copyfile_state_alloc() else { throw POSIXError(.ENOMEM) }
        defer { copyfile_state_free(state) }
        let context = CopyContext(session: self)
        let pointer = Unmanaged.passUnretained(context).toOpaque()
        let callback: copyfile_callback_t = { what, stage, state, source, _, pointer in
            guard let pointer else { return COPYFILE_QUIT }
            let context = Unmanaged<CopyContext>.fromOpaque(pointer).takeUnretainedValue()
            return context.receive(what, stage, state: state, source: source)
        }
        guard copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(callback, to: UnsafeRawPointer.self)) == 0,
              copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), pointer) == 0 else {
            throw POSIXError(.EINVAL)
        }
        // Clones suppress byte callbacks. The legacy nil-progress path keeps FileManager's fast copy.
        let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE | COPYFILE_NOFOLLOW | COPYFILE_EXCL)
        let status = copyfile(source.path, target.path, state, flags)
        let errorCode = context.errorCode ?? errno
        try checkCancellation()
        if let error = context.downloadError { throw error }
        guard status == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode), userInfo: [NSFilePathErrorKey: source.path])
        }
        let work = work(for: source)
        update(items: context.baseItems + work.items, bytes: context.baseBytes + work.bytes, name: source.lastPathComponent)
        try checkCancellation()
    }

    private final class CopyContext {
        let session: OperationProgressSession
        let baseItems: Int
        let baseBytes: Int64
        var finished = Work()
        var errorCode: Int32?
        var downloadError: Error?

        init(session: OperationProgressSession) {
            self.session = session
            baseItems = session.snapshot.completedItems
            baseBytes = session.snapshot.completedBytes
        }

        func receive(_ what: Int32, _ stage: Int32, state: copyfile_state_t?, source: UnsafePointer<CChar>?) -> Int32 {
            if session.progress.isCancelled { return COPYFILE_QUIT }
            if stage == COPYFILE_ERR {
                errorCode = errno
                return COPYFILE_QUIT
            }
            if let source {
                let url = URL(fileURLWithPath: String(cString: source))
                if what == COPYFILE_RECURSE_FILE && stage == COPYFILE_START {
                    do { try session.downloadIfNeeded(url) } catch {
                        downloadError = error
                        return COPYFILE_QUIT
                    }
                }
                var copied: off_t = 0
                if what == COPYFILE_RECURSE_FILE && stage == COPYFILE_FINISH {
                    finished.add(session.work(for: url))
                } else if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
                    if let state { _ = copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied) }
                    copied = min(copied, session.work(for: url).bytes)
                }
                session.update(items: baseItems + finished.items, bytes: baseBytes + finished.bytes + copied,
                               name: url.lastPathComponent)
            }
            return session.progress.isCancelled ? COPYFILE_QUIT : COPYFILE_CONTINUE
        }
    }
}
