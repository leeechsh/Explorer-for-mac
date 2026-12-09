import Foundation
import CoreServices
import Darwin

/// Cut and copy state. Syncing with the system pasteboard (NSPasteboard) is the UI's job;
/// this remembers "the last URLs cut" to decide whether a paste is a move.
public struct FileClipboard: Sendable, Equatable {
    public enum Mode: Sendable { case copy, cut }
    public private(set) var urls: [URL] = []
    public private(set) var mode: Mode = .copy
    public init() {}
    public mutating func set(_ urls: [URL], mode: Mode) { self.urls = urls; self.mode = mode }
    public mutating func clear() { urls = []; mode = .copy }
    /// Whether this URL is cut (shown dimmed in the list).
    public func isCut(_ url: URL) -> Bool { mode == .cut && urls.contains(url) }
}

public enum SizeFormatter {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB", "EB"]

    /// Size text: the right unit with three significant digits (as in the Windows properties window).
    /// 512 B, 1.5 KB, 12.3 MB, 123 MB, 0.97 GB. Units step by 1024.
    /// Moves to the next unit from 1000 so the number never exceeds three digits (bytes go up to 1023),
    /// and truncates so rounding never gives "1000 KB". Trailing zeros are removed (1.50 → 1.5).
    /// locale changes only the decimal separator. The default is a fixed format such as "1.5".
    public static func humanSize(_ bytes: Int64, locale: Locale = Locale(identifier: "en_US_POSIX")) -> String {
        let bytes = max(0, bytes)
        guard bytes >= 1024 else { return "\(bytes) B" }
        var value = Double(bytes) / 1024
        var index = 1
        while value >= 1000 && index < units.count - 1 { value /= 1024; index += 1 }
        let digits = value < 10 ? 2 : value < 100 ? 1 : 0
        let scale = pow(10, Double(digits))
        let truncated = (value * scale).rounded(.down) / scale
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = digits
        formatter.roundingMode = .down
        return "\(formatter.string(from: NSNumber(value: truncated)) ?? String(truncated)) \(units[index])"
    }
}

public enum WildcardMatcher {
    /// Search term matching. Supports "*" and "?" wildcards; without them, a case-insensitive substring match.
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

/// Name search including subfolders. Cancelable; delivers results in batches.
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
    /// Call on a background thread. onBatch is called on the calling thread.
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
    /// Recursive total (properties window). Stops when isCancelled is true and returns the total so far.
    /// Links at the chosen roots are followed; links met inside folders are not.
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

/// Volume kind used to pick icons under "Locations" in the navigation pane.
public enum VolumeKind: String, Hashable, Sendable {
    case `internal`, external, optical, network

    static let networkFormats: Set<String> = ["smbfs", "afpfs", "nfs", "webdav", "ftp", "cifs", "macfuse_network"]
    static let opticalFormats: Set<String> = ["cd9660", "udf", "cddafs"]

    /// The startup volume and internal disks are internal, network file systems network, CDs and DVDs optical, and the rest external.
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
    /// Ejectable volumes (external disks, disk images, network shares).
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
    /// Mounted volumes shown under "Locations" and "This Mac": the startup volume, external and removable disks, disk images and network shares.
    /// Hidden ones such as system volumes are left out.
    /// Called on the main thread whenever a window opens or a volume mounts, so it must never wait on a server.
    /// The mount list comes from the kernel's table without asking any file system (MNT_NOWAIT). Local volumes are then
    /// asked for their details as before. Network volumes are not: a hard NFS mount whose server stopped answering blocks
    /// every call on it for up to a minute, so they use the table's own name and its last known capacity.
    public static func volumes() -> [VolumeInfo] {
        var seen = Set<String>()
        var result = mounts().compactMap { mount -> VolumeInfo? in
            guard mount.isListed, seen.insert(mount.path).inserted else { return nil }
            return mount.isRemote ? remoteVolume(mount) : localVolume(mount)
        }
        if !seen.contains("/"), let root = localVolume(MountEntry(path: "/", type: "apfs", flags: UInt32(MNT_LOCAL))) {
            result.insert(root, at: 0)
        }
        return result.sorted(by: order)
    }

    /// One row of the kernel's mount table.
    public struct MountEntry: Sendable, Equatable {
        public let path: String
        public let type: String
        public let flags: UInt32
        /// What is mounted, such as "server:/export" or "//user@server/share".
        public var source: String = ""
        public var totalBytes: Int64 = 0
        public var availableBytes: Int64 = 0

        public init(path: String, type: String, flags: UInt32, source: String = "",
                    totalBytes: Int64 = 0, availableBytes: Int64 = 0) {
            self.path = path; self.type = type; self.flags = flags; self.source = source
            self.totalBytes = totalBytes; self.availableBytes = availableBytes
        }

        public var isReadOnly: Bool { flags & UInt32(MNT_RDONLY) != 0 }

        /// Volumes Finder hides (nobrowse) are left out, except the startup volume.
        public var isListed: Bool { path == "/" || flags & UInt32(MNT_DONTBROWSE) == 0 }

        /// Served over the network, so asking it anything can wait on the server.
        /// FUSE file systems such as SSHFS count too, whatever they report, because their answers come from another process.
        public var isRemote: Bool {
            let type = type.lowercased()
            return flags & UInt32(MNT_LOCAL) == 0 || VolumeKind.networkFormats.contains(type)
                || type.contains("fuse") || type == "webdav"
        }
    }

    /// Whether the path lies on a network volume, read from the mount table without touching the path itself.
    public static func isOnRemoteVolume(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let mount = mounts().filter { path == $0.path || path.hasPrefix($0.path == "/" ? "/" : $0.path + "/") }
            .max { $0.path.count < $1.path.count }
        return mount?.isRemote ?? false
    }

    /// The kernel's mount table. MNT_NOWAIT returns what the kernel already has, so it never waits on a file system.
    public static func mounts() -> [MountEntry] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        guard count > 0, let buffer else { return [] }
        defer { free(buffer) }
        return (0..<Int(count)).map { index in
            var entry = buffer[index]
            let path = withUnsafeBytes(of: &entry.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let type = withUnsafeBytes(of: &entry.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let source = withUnsafeBytes(of: &entry.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let block = Int64(entry.f_bsize)
            return MountEntry(path: path, type: type, flags: entry.f_flags, source: source,
                              totalBytes: Int64(entry.f_blocks) * block, availableBytes: Int64(entry.f_bavail) * block)
        }
    }

    static func remoteVolume(_ mount: MountEntry) -> VolumeInfo {
        let url = URL(fileURLWithPath: mount.path, isDirectory: true)
        return VolumeInfo(url: url, name: url.lastPathComponent, totalBytes: mount.totalBytes,
                          availableBytes: mount.availableBytes, isRemovable: false, isInternal: false,
                          kind: VolumeKind.classify(isRoot: false, isInternal: false, isLocal: false, format: mount.type),
                          isEjectable: true)
    }

    static func localVolume(_ mount: MountEntry) -> VolumeInfo? {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
            .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsEjectableKey, .isHiddenKey
        ]
        let url = URL(fileURLWithPath: mount.path, isDirectory: true)
        let isRoot = mount.path == "/"
        guard let values = try? url.resourceValues(forKeys: keys), isRoot || values.isHidden != true else { return nil }
        let isInternal = values.volumeIsInternal ?? false
        return VolumeInfo(
            url: url, name: values.volumeName ?? (isRoot ? "Macintosh HD" : url.lastPathComponent),
            totalBytes: Int64(values.volumeTotalCapacity ?? 0), availableBytes: Int64(values.volumeAvailableCapacity ?? 0),
            isRemovable: values.volumeIsRemovable ?? false, isInternal: isInternal,
            kind: VolumeKind.classify(isRoot: isRoot, isInternal: isInternal, isLocal: true, format: mount.type),
            isEjectable: !isRoot && (values.volumeIsEjectable ?? false)
        )
    }

    /// Startup volume, internal, external, optical, network. Same kinds sort by name.
    static func order(_ a: VolumeInfo, _ b: VolumeInfo) -> Bool {
        if (a.url.path == "/") != (b.url.path == "/") { return a.url.path == "/" }
        let rank: [VolumeKind] = [.internal, .external, .optical, .network]
        let ra = rank.firstIndex(of: a.kind) ?? 0, rb = rank.firstIndex(of: b.kind) ?? 0
        if ra != rb { return ra < rb }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}

/// Cloud storage locations: iCloud Drive and the File Provider folders under ~/Library/CloudStorage (OneDrive, Google Drive …).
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

    /// Cloud storage under home. iCloud Drive first, the rest by name.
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
            // Add the account name only when one service has several accounts.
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

/// Folders pinned to Quick access, saved in a JSON file.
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
    /// Without a saved file the defaults match the Finder sidebar: Applications, Desktop, Documents, Downloads.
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

/// FSEvents file-level watching. Reports content and metadata changes of the root and its direct children on the main queue (0.3 s debounce).
/// Symbolic links are resolved before watching starts; events deep in the subtree are ignored.
/// Deleting or renaming the watched path or a parent folder also calls onChange.
/// It never follows the path on its own, so callers must check the path is still valid, stop, and create a new watcher.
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

/// Read error kinds.
public enum FileAccess {
    /// Could not read for lack of permission. Folders such as ~/.Trash blocked by macOS privacy protection (Full Disk Access) land here too.
    public static func isPermissionDenied(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileReadNoPermissionError { return true }
        if error.domain == NSPOSIXErrorDomain, [Int(EPERM), Int(EACCES)].contains(error.code) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error { return isPermissionDenied(underlying) }
        return false
    }
}
