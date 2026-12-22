import Foundation

/// Sync status of an item in a cloud drive (File Provider: OneDrive, iCloud Drive and so on).
public enum CloudSyncState: Sendable {
    /// The content is not on this Mac (dataless). Opening it downloads it.
    case onlineOnly
    /// This Mac has the latest content. For a folder, every item inside has been downloaded.
    case local
    /// The folder still holds items that are not downloaded. Like Finder and Windows, a folder is judged by its contents.
    case partiallyOnline
    /// Uploading, downloading, or the cloud has a newer version.
    case syncing
    /// A conflict or an upload or download error.
    case error
    /// An item excluded from sync.
    case excluded
}

public struct CloudStatus: Equatable, Sendable {
    public let state: CloudSyncState
    public let isShared: Bool

    public init(state: CloudSyncState, isShared: Bool = false) {
        self.state = state
        self.isShared = isShared
    }

    /// Whether the status may change soon and needs reading again. Folder watching (FSEvents) cannot see upload progress.
    public var needsPolling: Bool { state == .syncing }
}

/// Plain copy of the sync values from URLResourceValues. URLResourceValues cannot be built directly, so tests build this.
struct CloudSyncFlags {
    enum Download { case notDownloaded, outdated, current, unknown }

    var isUbiquitous = false
    var download = Download.unknown
    var isDownloading = false
    var isUploading = false
    var hasConflicts = false
    var hasError = false
    var isExcluded = false
    var isShared = false
    var isDirectory = false

    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey,
        .ubiquitousItemIsUploadingKey, .ubiquitousItemHasUnresolvedConflictsKey,
        .ubiquitousItemDownloadingErrorKey, .ubiquitousItemUploadingErrorKey,
        .ubiquitousItemIsExcludedFromSyncKey, .ubiquitousItemIsSharedKey,
    ]

    init() {}

    init(_ values: URLResourceValues) {
        isUbiquitous = values.isUbiquitousItem == true
        switch values.ubiquitousItemDownloadingStatus {
        case .notDownloaded?: download = .notDownloaded
        case .downloaded?: download = .outdated
        case .current?: download = .current
        default: download = .unknown
        }
        isDownloading = values.ubiquitousItemIsDownloading == true
        isUploading = values.ubiquitousItemIsUploading == true
        hasConflicts = values.ubiquitousItemHasUnresolvedConflicts == true
        hasError = values.ubiquitousItemDownloadingError != nil || values.ubiquitousItemUploadingError != nil
        isExcluded = values.ubiquitousItemIsExcludedFromSync == true
        isShared = values.ubiquitousItemIsShared == true
        isDirectory = values.isDirectory == true
    }
}

public enum CloudStatusReader {
    /// Whether the folder is inside a cloud drive. If not, its items' status is never read (no cost for local folders).
    public static func isCloudLocation(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        var target = SymlinkLocation.resolve(url.standardizedFileURL)
        target.removeAllCachedResourceValues()
        return (try? target.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }

    /// Status of one item, or nil if it is not a cloud item. It asks the File Provider daemon, so it takes about 1 ms per item.
    public static func status(of url: URL) -> CloudStatus? {
        guard url.isFileURL else { return nil }
        var url = url
        // Cached values would keep the old status after a refresh.
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: CloudSyncFlags.keys) else { return nil }
        let flags = CloudSyncFlags(values)
        guard let status = status(from: flags) else { return nil }
        guard flags.isDirectory, status.state == .local else { return status }
        return folderStatus(status, fullyLocal: isFullyLocal(url))
    }

    /// A folder's own status is always "local"; correct it from its contents. If the check did not finish (nil), draw no icon.
    static func folderStatus(_ status: CloudStatus, fullyLocal: Bool?) -> CloudStatus? {
        switch fullyLocal {
        case true?: return status
        case false?: return CloudStatus(state: .partiallyOnline, isShared: status.isShared)
        case nil: return nil
        }
    }

    /// Whether every item in the folder is on this Mac. Files and folders not downloaded are placeholders with the dataless flag.
    /// Uses only lstat, so it never asks File Provider, stops at the first placeholder and never enters placeholder folders,
    /// so nothing gets downloaded. Links are not followed. Returns nil after looking at more than limit items (a big, fully local folder).
    public static func isFullyLocal(_ url: URL, limit: Int = 20_000) -> Bool? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        if info.st_flags & datalessFlag != 0 { return false }
        guard let root = strdup(url.path) else { return nil }
        defer { free(root) }
        var paths: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return nil }
        defer { fts_close(tree) }
        var seen = 0
        while let entry = fts_read(tree) {
            // Post-order visits repeat a directory already checked on the way in.
            if Int32(entry.pointee.fts_info) == FTS_DP { continue }
            if let stat = entry.pointee.fts_statp, stat.pointee.st_flags & datalessFlag != 0 { return false }
            seen += 1
            if seen > limit { return nil }
        }
        return true
    }

    /// Whether opening the file would download it first. One stat call, so it is cheap for local files too. Links are followed.
    public static func isPlaceholderFile(_ url: URL) -> Bool {
        var info = stat()
        guard url.isFileURL, stat(url.path, &info) == 0 else { return false }
        return info.st_flags & datalessFlag != 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// SF_DATALESS (sys/stat.h). Swift cannot import the macro, so the value is written out.
    static let datalessFlag: UInt32 = 0x4000_0000

    /// Priority: error > excluded > syncing > online only > local.
    /// "Not uploaded" alone does not count as syncing: some items, like .DS_Store, are never uploaded.
    static func status(from flags: CloudSyncFlags) -> CloudStatus? {
        guard flags.isUbiquitous else { return nil }
        let state: CloudSyncState
        if flags.hasConflicts || flags.hasError {
            state = .error
        } else if flags.isExcluded {
            state = .excluded
        } else if flags.isUploading || flags.isDownloading || flags.download == .outdated {
            state = .syncing
        } else if flags.download == .notDownloaded {
            state = .onlineOnly
        } else {
            state = .local
        }
        return CloudStatus(state: state, isShared: flags.isShared)
    }
}

/// Result of one read. A URL in checked but not in statuses is not a cloud item.
public struct CloudStatusBatch: Sendable {
    public let statuses: [URL: CloudStatus]
    public let checked: [URL]

    public init(statuses: [URL: CloudStatus], checked: [URL]) {
        self.statuses = statuses
        self.checked = checked
    }
}

/// Reads statuses in batches in the background so the list shows first even in big folders (2800 items ≈ 2 s).
/// A new load or cancel drops the previous request: a batch that finishes late never paints another folder.
public final class CloudStatusLoader: @unchecked Sendable {
    private let read: @Sendable (URL) -> CloudStatus?
    private let queue = DispatchQueue(label: "Explorer.CloudStatusLoader", qos: .utility)
    private let deliver: DispatchQueue
    private let lock = NSLock()
    private var generation = 0

    public init(deliverOn deliver: DispatchQueue = .main,
                read: @escaping @Sendable (URL) -> CloudStatus? = { CloudStatusReader.status(of: $0) }) {
        self.deliver = deliver
        self.read = read
    }

    /// Reads in urls order (put visible items first). onBatch and onFinish are called on the deliver queue.
    public func load(_ urls: [URL], batchSize: Int = 100,
                     onBatch: @escaping @Sendable (CloudStatusBatch) -> Void,
                     onFinish: @escaping @Sendable () -> Void = {}) {
        let token = lock.withLock { () -> Int in generation += 1; return generation }
        let size = max(1, batchSize)
        queue.async { [weak self] in
            guard let self else { return }
            var start = 0
            while start < urls.count {
                guard self.isCurrent(token) else { return }
                let slice = Array(urls[start..<min(start + size, urls.count)])
                var statuses: [URL: CloudStatus] = [:]
                for url in slice {
                    if let status = self.read(url) { statuses[url] = status }
                }
                let batch = CloudStatusBatch(statuses: statuses, checked: slice)
                self.deliver.async { if self.isCurrent(token) { onBatch(batch) } }
                start += size
            }
            self.deliver.async { if self.isCurrent(token) { onFinish() } }
        }
    }

    public func cancel() {
        lock.withLock { generation += 1 }
    }

    private func isCurrent(_ token: Int) -> Bool {
        lock.withLock { generation == token }
    }
}

/// Right-click "Download Now" and "Free Up Space". They never change data in the cloud, only whether this Mac keeps a copy.
public enum CloudActions {
    public struct Failure: Sendable {
        public let url: URL
        public let message: String

        public init(url: URL, message: String) {
            self.url = url
            self.message = message
        }
    }

    /// Requests a download of online-only files. Downloads continue in the background.
    /// startDownloadingUbiquitousItem does nothing for a folder, so folders are walked and each file is requested.
    /// Placeholder folders are entered too (their listing must be fetched before their files can download). Returns the number of files requested.
    @discardableResult
    public static func download(_ urls: [URL], isCancelled: () -> Bool = { false },
                                needsDownload: (URL) -> Bool = isOnlineOnlyFile,
                                start: (URL) throws -> Void = { try FileManager.default.startDownloadingUbiquitousItem(at: $0) },
                                failures: inout [Failure]) -> Int {
        var requested = 0
        func request(_ url: URL) {
            guard needsDownload(url) else { return }
            do { try start(url); requested += 1 }
            catch { failures.append(Failure(url: url, message: error.localizedDescription)) }
        }
        for url in urls {
            guard !isCancelled() else { break }
            guard isDirectory(url) else { request(url); continue }
            guard let enumerator = FileManager.default.enumerator(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .ubiquitousItemDownloadingStatusKey],
                options: [], errorHandler: { _, _ in true }
            ) else { continue }
            while !isCancelled(), let child = enumerator.nextObject() as? URL {
                if !isDirectory(child) { request(child) }
            }
        }
        return requested
    }

    /// Downloads the file and returns once its content is on this Mac. No thread waits meanwhile.
    public static func downloadAndWait(_ url: URL) async throws {
        let coordinator = NSFileCoordinator()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            coordinator.coordinate(with: [.readingIntent(with: url)], queue: OperationQueue()) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }

    /// Downloads the file and blocks until its content is on this Mac. For background work that must stop as soon as it is canceled:
    /// reading a placeholder directly blocks in the kernel until the whole download ends.
    /// onProgress gets the fraction downloaded whenever it changes, on the calling thread. Never called if the cloud drive reports none.
    static func download(_ url: URL, isCancelled: () -> Bool, onProgress: (Double) -> Void = { _ in }) throws {
        final class Outcome: @unchecked Sendable { var error: Error? }
        /// The system hands over the drive's progress on a thread of its own.
        final class Published: @unchecked Sendable {
            private let lock = NSLock()
            private var progress: Progress?
            func set(_ value: Progress?) { lock.withLock { progress = value } }
            var fraction: Double? { lock.withLock { progress }?.fractionCompleted }
        }
        let outcome = Outcome()
        let published = Published()
        let subscriber = Progress.addSubscriber(forFileURL: url) { progress in
            published.set(progress)
            return { published.set(nil) }
        }
        defer { Progress.removeSubscriber(subscriber) }
        var reported = 0.0
        let done = DispatchSemaphore(value: 0)
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(with: [.readingIntent(with: url)], queue: OperationQueue()) { error in
            outcome.error = error
            done.signal()
        }
        while done.wait(timeout: .now() + 0.1) == .timedOut {
            guard !isCancelled() else {
                coordinator.cancel()
                throw FileOperationError.cancelled
            }
            if let fraction = published.fraction, fraction > reported {
                reported = fraction
                onProgress(min(1, fraction))
            }
        }
        if let error = outcome.error { throw error }
    }

    /// Removes this Mac's copy and leaves a placeholder. For a folder the system handles the items inside.
    /// The system refuses files not uploaded yet, so no data is lost. Such items end up in failures.
    public static func freeUpSpace(_ urls: [URL],
                                   evict: (URL) throws -> Void = { try FileManager.default.evictUbiquitousItem(at: $0) },
                                   failures: inout [Failure]) {
        for url in urls {
            do { try evict(url) }
            catch { failures.append(Failure(url: url, message: error.localizedDescription)) }
        }
    }

    public static func isOnlineOnlyFile(_ url: URL) -> Bool {
        var url = url
        url.removeAllCachedResourceValues()
        return (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?
            .ubiquitousItemDownloadingStatus == .notDownloaded
    }

    /// Links are not followed.
    private static func isDirectory(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory
    }
}
