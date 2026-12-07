import Foundation

/// 클라우드 드라이브(File Provider: OneDrive, iCloud Drive 등) 항목의 동기화 상태.
public enum CloudSyncState: Sendable {
    /// 내용이 이 Mac 에 없다(dataless). 열면 내려받는다.
    case onlineOnly
    /// 이 Mac 에 최신 내용이 있다. 폴더는 안의 모든 항목이 내려받아져 있다.
    case local
    /// 폴더 안에 아직 내려받지 않은 항목이 있다. Finder 와 Windows 처럼 폴더는 내용으로 판단한다.
    case partiallyOnline
    /// 올리는 중, 내려받는 중, 또는 클라우드에 더 새 버전이 있다.
    case syncing
    /// 충돌이나 올리기·내려받기 오류.
    case error
    /// 동기화에서 제외된 항목.
    case excluded
}

public struct CloudStatus: Equatable, Sendable {
    public let state: CloudSyncState
    public let isShared: Bool

    public init(state: CloudSyncState, isShared: Bool = false) {
        self.state = state
        self.isShared = isShared
    }

    /// 상태가 곧 바뀔 수 있어 다시 읽어야 하는가. 올리기 진행은 폴더 감시(FSEvents)로 알 수 없다.
    public var needsPolling: Bool { state == .syncing }
}

/// URLResourceValues 의 동기화 값을 옮겨 담은 평범한 값. URLResourceValues 는 직접 만들 수 없어 테스트는 이것을 만든다.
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
    /// 폴더가 클라우드 드라이브 안에 있는가. 아니면 그 폴더 항목의 상태는 읽지 않는다(로컬 폴더 비용 0).
    public static func isCloudLocation(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        var target = SymlinkLocation.resolve(url.standardizedFileURL)
        target.removeAllCachedResourceValues()
        return (try? target.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }

    /// 항목 하나의 상태. 클라우드 항목이 아니면 nil. File Provider 데몬에 묻기 때문에 항목당 약 1ms 걸린다.
    public static func status(of url: URL) -> CloudStatus? {
        guard url.isFileURL else { return nil }
        var url = url
        // 캐시된 값을 쓰면 새로 고침해도 이전 상태가 남는다.
        url.removeAllCachedResourceValues()
        guard let values = try? url.resourceValues(forKeys: CloudSyncFlags.keys) else { return nil }
        let flags = CloudSyncFlags(values)
        guard let status = status(from: flags) else { return nil }
        guard flags.isDirectory, status.state == .local else { return status }
        return folderStatus(status, fullyLocal: isFullyLocal(url))
    }

    /// 폴더 자신의 상태는 늘 "로컬"이다. 내용으로 고친다. 검사를 끝내지 못했으면(nil) 아이콘을 그리지 않는다.
    static func folderStatus(_ status: CloudStatus, fullyLocal: Bool?) -> CloudStatus? {
        switch fullyLocal {
        case true?: return status
        case false?: return CloudStatus(state: .partiallyOnline, isShared: status.isShared)
        case nil: return nil
        }
    }

    /// 폴더 안의 모든 항목이 이 Mac 에 있는가. 내려받지 않은 파일·폴더는 dataless 플래그가 붙은 자리표시자다.
    /// lstat 만 쓰므로 File Provider 에 묻지 않고, 첫 자리표시자에서 멈추며, 자리표시자 폴더 안으로는 들어가지 않아
    /// 아무것도 내려받게 하지 않는다. 링크는 따라가지 않는다. limit 개를 넘게 보면 nil (끝까지 모두 로컬인 큰 폴더).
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

    /// SF_DATALESS (sys/stat.h). Swift 에서 매크로를 가져오지 못해 값을 적는다.
    private static let datalessFlag: UInt32 = 0x4000_0000

    /// 우선순위: 오류 > 제외 > 동기화 중 > 온라인 전용 > 로컬.
    /// "올리지 않음"만으로는 동기화 중으로 보지 않는다: .DS_Store 처럼 영영 올라가지 않는 항목이 있다.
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

/// 한 번에 읽은 결과. checked 에는 있지만 statuses 에 없는 URL 은 클라우드 항목이 아니다.
public struct CloudStatusBatch: Sendable {
    public let statuses: [URL: CloudStatus]
    public let checked: [URL]

    public init(statuses: [URL: CloudStatus], checked: [URL]) {
        self.statuses = statuses
        self.checked = checked
    }
}

/// 상태를 백그라운드에서 묶음으로 읽는다. 큰 폴더(2800개 ≈ 2초)에서도 목록은 먼저 보이게 한다.
/// 새 load 나 cancel 은 이전 요청을 버린다: 늦게 끝난 묶음이 다른 폴더에 칠해지지 않는다.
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

    /// urls 순서대로 읽는다(보이는 항목을 앞에 두라). onBatch·onFinish 는 deliver 큐에서 불린다.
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

/// 오른쪽 클릭 "지금 다운로드"와 "공간 확보". 클라우드의 데이터는 바꾸지 않고 이 Mac 에 둘지만 바꾼다.
public enum CloudActions {
    public struct Failure: Sendable {
        public let url: URL
        public let message: String
    }

    /// 온라인 전용 파일의 내려받기를 요청한다. 내려받기는 백그라운드에서 진행된다.
    /// startDownloadingUbiquitousItem 은 폴더에 쓰면 아무것도 하지 않으므로, 폴더는 안을 돌며 파일마다 요청한다.
    /// 자리표시자 폴더도 들어간다(목록을 가져와야 그 안의 파일을 내려받을 수 있다). 요청한 파일 수를 돌려준다.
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

    /// 이 Mac 의 사본을 지우고 자리표시자로 바꾼다. 폴더는 시스템이 안의 항목까지 처리한다.
    /// 아직 올라가지 않은 파일은 시스템이 거부하므로 데이터를 잃지 않는다. 그런 항목은 failures 에 담긴다.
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

    /// 링크는 따라가지 않는다.
    private static func isDirectory(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory
    }
}
