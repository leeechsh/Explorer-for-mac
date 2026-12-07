import Foundation
import CoreServices
import Darwin

/// 잘라내기/복사 상태. 시스템 대지(NSPasteboard) 연동은 UI 쪽 책임이고,
/// 여기서는 "마지막으로 잘라낸 URL 목록" 을 기억해 붙여넣기 시 이동인지 판단한다.
public struct FileClipboard: Sendable, Equatable {
    public enum Mode: Sendable { case copy, cut }
    public private(set) var urls: [URL] = []
    public private(set) var mode: Mode = .copy
    public init() {}
    public mutating func set(_ urls: [URL], mode: Mode) { self.urls = urls; self.mode = mode }
    public mutating func clear() { urls = []; mode = .copy }
    /// 이 URL 이 잘라내기 상태인가 (목록에서 흐리게 표시).
    public func isCut(_ url: URL) -> Bool { mode == .cut && urls.contains(url) }
}

public enum SizeFormatter {
    /// Windows 자세히 보기 식 크기 표기. KB 단위로 올림하고 천 단위 구분을 넣는다.
    /// 0B → "0 KB", 1B → "1 KB", 1025B → "2 KB", 1_263_616B → "1,234 KB".
    /// locale 은 숫자 구분 기호만 바꾼다. 기본값은 "1,234" 처럼 고정 형식.
    public static func explorerSize(_ bytes: Int64, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let bytes = max(0, bytes)
        let kilobytes = bytes / 1024 + (bytes % 1024 == 0 ? 0 : 1)
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSize = 3
        formatter.maximumFractionDigits = 0
        return "\(formatter.string(from: NSNumber(value: kilobytes)) ?? String(kilobytes)) KB"
    }
    /// 상태 표시줄/속성 창용: "1.5 MB", "3.2 GB".
    public static func humanSize(_ bytes: Int64, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB", "EB"]
        var value = Double(max(0, bytes))
        var index = 0
        while value >= 1024 && index < units.count - 1 { value /= 1024; index += 1 }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = index == 0 ? 0 : 1
        formatter.minimumFractionDigits = 0
        return "\(formatter.string(from: NSNumber(value: value)) ?? String(value)) \(units[index])"
    }
}

public enum WildcardMatcher {
    /// 검색어 매칭. "*", "?" 와일드카드 지원, 없으면 대소문자 무시 부분 일치.
    public static func matches(_ name: String, pattern: String) -> Bool {
        guard !pattern.isEmpty else { return true }
        let pattern = pattern.lowercased()
        let name = name.lowercased()
        guard pattern.contains("*") || pattern.contains("?") else { return name.contains(pattern) }
        let text = Array(name)
        let glob = Array(pattern)
        var i = 0, j = 0
        var star: Int?, retry = 0
        while i < text.count {
            if j < glob.count && (glob[j] == "?" || glob[j] == text[i]) { i += 1; j += 1 }
            else if j < glob.count && glob[j] == "*" { star = j; j += 1; retry = i }
            else if let lastStar = star { retry += 1; i = retry; j = lastStar + 1 }
            else { return false }
        }
        while j < glob.count && glob[j] == "*" { j += 1 }
        return j == glob.count
    }
}

/// 하위 폴더까지 이름 검색. 취소 가능, 배치로 결과 전달.
public final class FileSearch: @unchecked Sendable {
    private let root: URL
    private let query: String
    private let showHidden: Bool
    private let lock = NSLock()
    private var cancelled = false
    private var running = false

    public init(root: URL, query: String, showHidden: Bool) {
        self.root = root; self.query = query; self.showHidden = showHidden
    }
    /// 백그라운드 스레드에서 호출하라. onBatch 는 호출한 스레드에서 불린다.
    public func run(batchSize: Int = 200, onBatch: ([FileItem]) -> Void) {
        let canRun = lock.withLock {
            guard !cancelled && !running else { return false }
            running = true
            return true
        }
        guard canRun else { return }
        defer { lock.withLock { running = false } }
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !showHidden { options.insert(.skipsHiddenFiles) }
        // A symlinked search root is followed; links found inside it are not (avoids cycles).
        let location = SymlinkLocation(root)
        guard let enumerator = FileManager.default.enumerator(
            at: location.resolved, includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: options, errorHandler: { _, _ in true }
        ) else { return }
        var batch: [FileItem] = []
        let limit = max(1, batchSize)
        while !isCancelled, let url = enumerator.nextObject() as? URL {
            guard let item = try? FileItem.load(location.mapped(url)) else { continue }
            if !showHidden && item.isHidden { enumerator.skipDescendants(); continue }
            guard WildcardMatcher.matches(item.name, pattern: query) else { continue }
            batch.append(item)
            if batch.count >= limit {
                guard !isCancelled else { return }
                onBatch(batch)
                batch.removeAll(keepingCapacity: true)
            }
        }
        if !batch.isEmpty && !isCancelled { onBatch(batch) }
    }
    public func cancel() { lock.withLock { cancelled = true } }
    private var isCancelled: Bool { lock.withLock { cancelled } }
}

public struct FolderStats: Sendable, Equatable {
    public var totalBytes: Int64 = 0
    public var fileCount: Int = 0
    public var folderCount: Int = 0
    public init() {}
}

public enum FolderSizeCalculator {
    /// 재귀 합계 (속성 창). isCancelled 가 true 면 중단하고 그때까지 합계를 돌려준다.
    /// 선택한 루트의 링크는 따라가며, 폴더 안에서 만난 링크는 따라가지 않는다.
    public static func stats(for urls: [URL], isCancelled: () -> Bool = { false }) -> FolderStats {
        var result = FolderStats()
        var visited = Set<String>()
        func include(_ url: URL, isRoot: Bool) -> Bool {
            guard !isCancelled() else { return false }
            guard visited.insert(url.standardizedFileURL.path).inserted,
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                // The selected container itself is not part of its contents count.
                if !isRoot { result.folderCount += 1 }
                return true
            }
            result.fileCount += 1
            let bytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            result.totalBytes = result.totalBytes > Int64.max - bytes ? Int64.max : result.totalBytes + bytes
            return false
        }
        for selected in urls {
            guard !isCancelled() else { break }
            let url = selected.resolvingSymlinksInPath()
            guard include(url, isRoot: true),
                  let enumerator = FileManager.default.enumerator(
                    at: url, includingPropertiesForKeys: nil, errorHandler: { _, _ in true }
                  ) else { continue }
            while !isCancelled(), let child = enumerator.nextObject() as? URL {
                // Calling skipDescendants on a file can skip the next directory's contents on macOS.
                if !include(child, isRoot: false),
                   (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
            }
        }
        return result
    }
}

/// 탐색 창 "위치" 에서 아이콘을 고르는 볼륨 종류.
public enum VolumeKind: String, Hashable, Sendable {
    case `internal`, external, optical, network

    static let networkFormats: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs", "macfuse_network"]
    static let opticalFormats: Set<String> = ["cd9660", "udf", "cddafs"]

    /// 시동 볼륨과 내장 디스크는 internal, 네트워크 파일 시스템은 network, CD·DVD 는 optical, 나머지는 external.
    public static func classify(isRoot: Bool, isInternal: Bool, isLocal: Bool, format: String?) -> VolumeKind {
        let format = format?.lowercased() ?? ""
        if isRoot { return .internal }
        if !isLocal || networkFormats.contains(format) { return .network }
        if opticalFormats.contains(format) { return .optical }
        return isInternal ? .internal : .external
    }
}

public struct VolumeInfo: Hashable, Sendable {
    public let url: URL
    public let name: String
    public let totalBytes: Int64
    public let availableBytes: Int64
    public let isRemovable: Bool
    public let isInternal: Bool
    public let kind: VolumeKind
    /// 꺼낼 수 있는 볼륨 (외장 디스크, 디스크 이미지, 네트워크 공유).
    public let isEjectable: Bool
    public init(url: URL, name: String, totalBytes: Int64, availableBytes: Int64, isRemovable: Bool, isInternal: Bool,
                kind: VolumeKind? = nil, isEjectable: Bool = false) {
        self.url = url; self.name = name; self.totalBytes = totalBytes
        self.availableBytes = availableBytes; self.isRemovable = isRemovable; self.isInternal = isInternal
        self.kind = kind ?? (isInternal ? .internal : .external)
        self.isEjectable = isEjectable
    }
}

public enum VolumeLister {
    /// 탐색 창 "위치" 와 "내 Mac" 에 보일 마운트된 볼륨: 시동 볼륨, 외장·이동식 디스크, 디스크 이미지, 네트워크 공유.
    /// 시스템 볼륨처럼 숨겨진 것은 뺀다.
    public static func volumes() -> [VolumeInfo] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeIsEjectableKey,
            .volumeTypeNameKey, .isHiddenKey
        ]
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        var urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        if !urls.contains(where: { $0.path == "/" }) { urls.insert(root, at: 0) }
        var seen = Set<String>()
        return urls.compactMap { url in
            guard seen.insert(url.standardizedFileURL.path).inserted,
                  let values = try? url.resourceValues(forKeys: keys),
                  url.path == "/" || values.isHidden != true else { return nil }
            let isRoot = url.path == "/"
            let isInternal = values.volumeIsInternal ?? false
            return VolumeInfo(
                url: url, name: values.volumeName ?? (isRoot ? "Macintosh HD" : url.lastPathComponent),
                totalBytes: Int64(values.volumeTotalCapacity ?? 0), availableBytes: Int64(values.volumeAvailableCapacity ?? 0),
                isRemovable: values.volumeIsRemovable ?? false, isInternal: isInternal,
                kind: VolumeKind.classify(isRoot: isRoot, isInternal: isInternal, isLocal: values.volumeIsLocal ?? true,
                                          format: values.volumeTypeName),
                isEjectable: !isRoot && (values.volumeIsEjectable ?? false || values.volumeIsLocal == false)
            )
        }.sorted(by: order)
    }

    /// 시동 볼륨, 내장, 외장, 광학, 네트워크 순. 같은 종류는 이름순.
    static func order(_ a: VolumeInfo, _ b: VolumeInfo) -> Bool {
        if (a.url.path == "/") != (b.url.path == "/") { return a.url.path == "/" }
        let rank: [VolumeKind] = [.internal, .external, .optical, .network]
        let ra = rank.firstIndex(of: a.kind) ?? 0, rb = rank.firstIndex(of: b.kind) ?? 0
        if ra != rb { return ra < rb }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}

/// 클라우드 저장소 위치: iCloud Drive 와 ~/Library/CloudStorage 아래의 File Provider 폴더 (OneDrive, Google Drive …).
public struct CloudDrive: Hashable, Sendable {
    public let name: String
    public let url: URL
    public let isICloud: Bool
    public init(name: String, url: URL, isICloud: Bool) {
        self.name = name; self.url = url; self.isICloud = isICloud
    }
}

public enum CloudDriveLister {
    private static let providerNames = ["GoogleDrive": "Google Drive"]

    /// home 아래의 클라우드 저장소. iCloud Drive 가 먼저, 나머지는 이름순.
    public static func drives(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [CloudDrive] {
        let manager = FileManager.default
        var drives: [CloudDrive] = []
        let iCloud = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        if isFolder(iCloud) { drives.append(CloudDrive(name: "iCloud Drive", url: iCloud, isICloud: true)) }
        let storage = home.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let folders = ((try? manager.contentsOfDirectory(at: storage, includingPropertiesForKeys: [.isDirectoryKey],
                                                         options: [.skipsHiddenFiles])) ?? []).filter(isFolder)
        let named = folders.map { url -> (provider: String, account: String?, url: URL) in
            let folder = url.lastPathComponent
            guard let dash = folder.firstIndex(of: "-") else { return (folder, nil, url) }
            let account = String(folder[folder.index(after: dash)...])
            return (String(folder[..<dash]), account.isEmpty ? nil : account, url)
        }
        var counts: [String: Int] = [:]
        for entry in named { counts[entry.provider, default: 0] += 1 }
        drives += named.map { entry in
            let provider = providerNames[entry.provider] ?? entry.provider
            // 같은 서비스의 계정이 여럿일 때만 계정 이름을 붙인다.
            let name = counts[entry.provider, default: 0] > 1 && entry.account != nil
                ? "\(provider) (\(entry.account!))" : provider
            return CloudDrive(name: name, url: entry.url, isICloud: false)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return drives
    }

    private static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

/// 빠른 액세스 고정 폴더. JSON 파일에 저장.
public final class PinnedFolderStore: @unchecked Sendable {
    private let storageURL: URL
    private let lock = NSLock()
    private var storedFolders: [URL]

    public init(storageURL: URL) {
        self.storageURL = storageURL
        if let data = try? Data(contentsOf: storageURL), let paths = try? JSONDecoder().decode([String].self, from: data) {
            var seen = Set<String>()
            storedFolders = paths.compactMap { path in
                let url = path.hasPrefix("file://") ? URL(string: path) : URL(fileURLWithPath: path)
                guard let url, url.isFileURL, seen.insert(url.standardizedFileURL.path).inserted else { return nil }
                return url.standardizedFileURL
            }
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            storedFolders = [URL(fileURLWithPath: "/Applications", isDirectory: true)]
                + ["Desktop", "Documents", "Downloads"].map { home.appendingPathComponent($0, isDirectory: true) }
        }
    }
    /// 저장 파일이 없으면 기본값은 Finder 사이드바와 같다: 응용 프로그램, 데스크탑, 문서, 다운로드.
    public var folders: [URL] { lock.withLock { storedFolders } }
    public func pin(_ url: URL) {
        guard url.isFileURL else { return }
        lock.withLock {
            let url = url.standardizedFileURL
            guard !storedFolders.contains(where: { $0.path == url.path }) else { return }
            storedFolders.append(url)
            save()
        }
    }
    public func unpin(_ url: URL) {
        lock.withLock {
            storedFolders.removeAll { $0.path == url.standardizedFileURL.path }
            save()
        }
    }
    public func isPinned(_ url: URL) -> Bool { lock.withLock { storedFolders.contains { $0.path == url.standardizedFileURL.path } } }
    public func move(from: Int, to: Int) {
        lock.withLock {
            guard storedFolders.indices.contains(from), storedFolders.indices.contains(to), from != to else { return }
            let folder = storedFolders.remove(at: from)
            storedFolders.insert(folder, at: to)
            save()
        }
    }

    // Called with the lock held so an older snapshot can never overwrite a newer one.
    private func save() {
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(storedFolders.map(\.path))
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // The public mutation API is nonthrowing; retain the in-memory state on disk errors.
        }
    }
}

/// FSEvents 파일 단위 감시. 루트와 직속 자식의 내용/메타데이터 변경을 main 큐에서 알린다 (0.3초 디바운스).
/// 심볼릭 링크는 감시 시작 전에 해석하며, 깊은 하위 트리의 이벤트는 무시한다.
/// 감시 경로 또는 상위 폴더의 삭제/이름 변경도 onChange 를 호출한다.
/// 경로를 자동으로 따라가지 않으므로 호출자는 경로 유효성을 확인하고 stop 후 새 감시자를 만들어야 한다.
public final class DirectoryWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "ExplorerCore.DirectoryWatcher")
    private var stream: FSEventStreamRef?
    private var pending: DispatchWorkItem?
    private var generation: UInt64 = 0
    private var stopped = false

    private final class CallbackContext {
        weak var watcher: DirectoryWatcher?
        let rootPath: String
        let onChange: @Sendable () -> Void
        init(watcher: DirectoryWatcher, rootPath: String, onChange: @escaping @Sendable () -> Void) {
            self.watcher = watcher
            self.rootPath = rootPath
            self.onChange = onChange
        }

        func includes(path: String, flags: FSEventStreamEventFlags) -> Bool {
            if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0 { return true }
            let url = URL(fileURLWithPath: path)
            return url.path == rootPath || url.deletingLastPathComponent().path == rootPath
        }
    }

    public init(url: URL, onChange: @escaping @Sendable () -> Void) {
        let url = url.standardizedFileURL.resolvingSymlinksInPath()
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            stopped = true
            return
        }
        // FSEvents reports POSIX paths, including /private/var even when Foundation abbreviates it
        // to /var. realpath keeps comparison stable after an event's file has already been deleted.
        guard let resolved = realpath(url.path, nil) else { stopped = true; return }
        let rootPath = String(cString: resolved)
        free(resolved)
        let holder = CallbackContext(watcher: self, rootPath: rootPath, onChange: onChange)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(holder).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                return UnsafeRawPointer(Unmanaged<CallbackContext>.fromOpaque(pointer).retain().toOpaque())
            },
            release: { pointer in
                if let pointer { Unmanaged<CallbackContext>.fromOpaque(pointer).release() }
            }, copyDescription: nil
        )
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot |
                                            kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagUseCFTypes)
        let createdStream = withExtendedLifetime(holder) {
            FSEventStreamCreate(nil, { _, info, count, eventPaths, eventFlags, _ in
                guard let info else { return }
                let holder = Unmanaged<CallbackContext>.fromOpaque(info).takeUnretainedValue()
                let paths = unsafeBitCast(eventPaths, to: NSArray.self)
                for index in 0..<count {
                    if let path = paths[index] as? String, holder.includes(path: path, flags: eventFlags[index]) {
                        holder.watcher?.schedule(holder.onChange)
                        break
                    }
                }
            }, &context, [rootPath] as CFArray,
               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.05, flags)
        }
        guard let stream = createdStream else {
            stopped = true
            return
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            stopped = true
            return
        }
        self.stream = stream
    }
    public func stop() {
        let oldStream = lock.withLock {
            stopped = true
            generation &+= 1
            pending?.cancel()
            pending = nil
            let old = stream
            stream = nil
            return old
        }
        if let oldStream {
            FSEventStreamStop(oldStream)
            FSEventStreamInvalidate(oldStream)
            FSEventStreamRelease(oldStream)
        }
    }
    deinit { stop() }

    private func schedule(_ onChange: @escaping @Sendable () -> Void) {
        lock.withLock {
            guard !stopped else { return }
            pending?.cancel()
            generation &+= 1
            let token = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let active = self.lock.withLock { !self.stopped && self.generation == token }
                if active { onChange() }
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
    }
}

/// 읽기 오류 분류.
public enum FileAccess {
    /// 권한이 없어 읽지 못했다. macOS 개인정보 보호(전체 디스크 접근 권한)가 막은 ~/.Trash 같은 폴더도 여기에 든다.
    public static func isPermissionDenied(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoPermissionError { return true }
        if error.domain == NSPOSIXErrorDomain, [Int(EPERM), Int(EACCES)].contains(error.code) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error { return isPermissionDenied(underlying) }
        return false
    }
}
