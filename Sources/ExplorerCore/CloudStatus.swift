import Foundation

/// 클라우드 드라이브(File Provider: OneDrive, iCloud Drive 등) 항목의 동기화 상태.
public enum CloudSyncState: Sendable {
    /// 내용이 이 Mac 에 없다(dataless). 열면 내려받는다.
    case onlineOnly
    /// 이 Mac 에 최신 내용이 있다.
    case local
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

    static let keys: Set<URLResourceKey> = [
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
        return status(from: CloudSyncFlags(values))
    }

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
