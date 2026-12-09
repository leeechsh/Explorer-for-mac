import Foundation
import Darwin

/// A saved network location: an SMB, NFS or SSHFS share and the local folder it mounts on.
/// Holds no password or key contents. SMB and NFS use the system's saved sign-in; SSHFS uses ssh's own keys and agent.
public struct NetworkShare: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case smb = "SMB", nfs = "NFS", sshfs = "SSHFS"
    }

    public var id: UUID
    public var name: String
    public var kind: Kind
    /// Server name, IP address, or for SSHFS an alias from ~/.ssh/config.
    public var host: String
    public var port: Int?
    public var user: String?
    /// Absolute path on the server. For SMB, "/" and the share name.
    public var remotePath: String
    /// Local folder the share mounts on. May start with "~/".
    public var localPath: String
    /// Locations with the same group connect and disconnect together.
    public var group: String?
    public var readOnly: Bool
    /// SSHFS only: a private key file. Without one, ssh's usual keys and agent are used.
    public var sshKey: String?
    /// SSHFS only: the server follows symbolic links.
    public var followSymlinks: Bool
    /// SSHFS only: mount with macFUSE's FSKit back end instead of its kernel extension.
    public var usesFSKit: Bool

    public init(id: UUID = UUID(), name: String, kind: Kind, host: String, port: Int? = nil, user: String? = nil,
                remotePath: String, localPath: String? = nil, group: String? = nil, readOnly: Bool = true,
                sshKey: String? = nil, followSymlinks: Bool = false, usesFSKit: Bool = false) {
        self.id = id; self.name = name; self.kind = kind; self.host = host; self.port = port; self.user = user
        self.remotePath = remotePath; self.localPath = localPath ?? Self.defaultLocalPath(for: name)
        self.group = group; self.readOnly = readOnly; self.sshKey = sshKey
        self.followSymlinks = followSymlinks; self.usesFSKit = usesFSKit
    }

    /// New locations mount in ~/Volumes, named after the location.
    public static func defaultLocalPath(for name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: .whitespaces)
        let folder = cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "Network" : cleaned
        return "~/Volumes/" + folder
    }

    /// The local folder as an absolute path, as the kernel's mount table spells it.
    public var mountPoint: String { Self.kernelPath(Self.expand(localPath)) }

    /// The kernel records /tmp, /var and /etc by their real place in /private, but Foundation drops that prefix
    /// (NSHomeDirectory does too). Done on the text alone: resolving links on disk could wait on a network mount.
    public static func kernelPath(_ path: String) -> String {
        for link in ["/tmp", "/var", "/etc"] where path == link || path.hasPrefix(link + "/") { return "/private" + path }
        return path
    }

    public var mountPointURL: URL { URL(fileURLWithPath: mountPoint, isDirectory: true) }

    /// What the system reports as the mount's source for NFS and SSHFS: "host:/path", or "user@host:/path" for SSHFS.
    /// An SSHFS location with no path gives "host:", which sshfs mounts as the user's home folder on the server.
    public var source: String {
        let prefix = kind == .sshfs && !(user ?? "").isEmpty ? user! + "@" : ""
        return "\(prefix)\(host):\(remotePath)"
    }

    /// Mounts outside /Volumes and ~/Volumes are plumbing for other folders, so they are hidden from Finder and Explorer.
    public var isBrowsable: Bool {
        let path = mountPoint
        let home = Self.kernelPath(Self.expand("~/Volumes/"))
        return path.hasPrefix("/Volumes/") || path.hasPrefix(home)
    }

    public static func expand(_ path: String) -> String {
        guard path == "~" || path.hasPrefix("~/") else { return path }
        return NSHomeDirectory() + path.dropFirst()
    }
}

// MARK: - Validation

/// Why a location can't be saved or mounted.
public enum NetworkShareIssue: String, Codable, Sendable, Equatable {
    case missingName, invalidHost, invalidPort, invalidUser, invalidRemotePath, missingShareName,
         invalidLocalPath, invalidKeyPath, duplicateLocalPath

    public var message: String {
        switch self {
        case .missingName: return CL("Enter a name.")
        case .invalidHost: return CL("Enter a server name, IP address or SSH alias.")
        case .invalidPort: return CL("The port must be between 1 and 65535.")
        case .invalidUser: return CL("The user name contains characters that aren’t allowed.")
        case .invalidRemotePath: return CL("The path on the server must start with /.")
        case .missingShareName: return CL("Enter the share name, such as /Public.")
        case .invalidLocalPath: return CL("Choose a full path for the local folder.")
        case .invalidKeyPath: return CL("The SSH key must be a full path.")
        case .duplicateLocalPath: return CL("Another network location already uses this folder.")
        }
    }
}

extension NetworkShare {
    /// The first problem with this location on its own, or nil.
    public func validate() -> NetworkShareIssue? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return .missingName }
        if !Self.matches(host, #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#) { return .invalidHost }
        if let port, !(1...65535).contains(port) { return .invalidPort }
        if let user, !user.isEmpty, !Self.matches(user, #"^[A-Za-z0-9_][A-Za-z0-9_.@-]*$"#) { return .invalidUser }
        // An empty SSHFS path mounts the user's home folder on the server ("host:").
        let homeFolder = kind == .sshfs && remotePath.isEmpty
        if !homeFolder && !remotePath.hasPrefix("/") || remotePath.rangeOfCharacter(from: .controlCharacters) != nil {
            return .invalidRemotePath
        }
        if kind == .smb && remotePath.count < 2 { return .missingShareName }
        let path = mountPoint
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if !path.hasPrefix("/") || path == "/" || path.hasSuffix("/") || path.contains("//")
            || parts.contains("..") || parts.contains(".") || path.rangeOfCharacter(from: .controlCharacters) != nil {
            return .invalidLocalPath
        }
        if kind == .sshfs, let key = sshKey, !key.isEmpty {
            let expanded = Self.expand(key)
            if !expanded.hasPrefix("/") || expanded.contains(",") || expanded.rangeOfCharacter(from: .controlCharacters) != nil {
                return .invalidKeyPath
            }
        }
        return nil
    }

    /// The first problem in a list: one location's own, or two locations sharing a folder.
    public static func validate(_ shares: [NetworkShare]) -> (UUID, NetworkShareIssue)? {
        var folders = Set<String>()
        for share in shares {
            if let issue = share.validate() { return (share.id, issue) }
            if !folders.insert(share.mountPoint).inserted { return (share.id, .duplicateLocalPath) }
        }
        return nil
    }

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}

// MARK: - Mount state

/// Whether a location is mounted, judged from the kernel's mount table without touching the share.
public enum NetworkShareState: Equatable, Sendable {
    case disconnected
    case connected(readOnly: Bool)
    /// Something else is mounted on the location's folder.
    case occupied
}

extension NetworkShare {
    public func state(in mounts: [VolumeLister.MountEntry], sessions: NetworkSessionStore) -> NetworkShareState {
        guard let mount = mounts.last(where: { $0.path == mountPoint }) else { return .disconnected }
        return matches(mount, sessions: sessions) ? .connected(readOnly: mount.isReadOnly) : .occupied
    }

    /// Whether this mount is this location.
    public func matches(_ mount: VolumeLister.MountEntry, sessions: NetworkSessionStore) -> Bool {
        guard mount.path == mountPoint else { return false }
        let type = mount.type.lowercased()
        switch kind {
        case .nfs:
            return type == "nfs" && mount.source == source
        case .sshfs:
            if NetworkSessionStore.isFSKitVolume(mount) { return sessions.matches(self, mount: mount) }
            return (type.contains("fuse") || type.contains("sshfs")) && mount.source == source
        case .smb:
            // The system reports "//[user@]host[:port]/share".
            guard type == "smbfs", mount.source.hasPrefix("//"),
                  let url = URLComponents(string: "smb:" + mount.source), let mountedHost = url.host else { return false }
            let samePort = url.port == nil || url.port == (port ?? 445)
            let sameUser = (user ?? "").isEmpty || url.user?.caseInsensitiveCompare(user!) == .orderedSame
            return mountedHost.caseInsensitiveCompare(host) == .orderedSame
                && (url.path.removingPercentEncoding ?? url.path).caseInsensitiveCompare(remotePath) == .orderedSame
                && samePort && sameUser
        }
    }
}

/// FSKit mounts report only a session UUID as their source, so the helper records which location each session belongs to.
/// One small file per location in the sessions folder.
public struct NetworkSessionStore: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    struct Receipt: Codable, Equatable {
        var source: String
        var local: String
        var port: Int?
        var volume: String
    }

    public static func isFSKitVolume(_ mount: VolumeLister.MountEntry) -> Bool {
        let type = mount.type.lowercased()
        return (type == "macfuse" || type == "macfuse-local") && mount.source.hasPrefix("macfuse://")
            && UUID(uuidString: String(mount.source.dropFirst("macfuse://".count))) != nil
    }

    func url(for share: NetworkShare) -> URL { directory.appendingPathComponent(share.id.uuidString) }

    func receipt(_ share: NetworkShare, _ mount: VolumeLister.MountEntry) -> Receipt {
        Receipt(source: share.source, local: share.mountPoint, port: share.port, volume: mount.source)
    }

    public func record(_ share: NetworkShare, mount: VolumeLister.MountEntry) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(receipt(share, mount)).write(to: url(for: share), options: .atomic)
    }

    public func forget(_ share: NetworkShare) {
        try? FileManager.default.removeItem(at: url(for: share))
    }

    func matches(_ share: NetworkShare, mount: VolumeLister.MountEntry) -> Bool {
        guard let data = try? Data(contentsOf: url(for: share)),
              let saved = try? JSONDecoder().decode(Receipt.self, from: data) else { return false }
        return saved == receipt(share, mount)
    }
}

// MARK: - Storage

/// Saved network locations. A file that can't be read is never overwritten, so a damaged or newer file isn't lost.
public final class NetworkShareStore: @unchecked Sendable {
    public enum StoreError: Error, Equatable {
        case unreadable
        case invalid(UUID, NetworkShareIssue)
    }

    public let fileURL: URL
    private let lock = NSLock()
    private var stored: [NetworkShare]
    /// True when the file exists but couldn't be read. Saving is refused until it is fixed or removed.
    public let isDamaged: Bool

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL) {
            let file = try? JSONDecoder().decode(File.self, from: data)
            stored = file?.locations ?? []
            isDamaged = file == nil
        } else {
            stored = []
            isDamaged = FileManager.default.fileExists(atPath: fileURL.path)
        }
    }

    /// Explorer's support folder: ~/Library/Application Support/Explorer.
    public static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Explorer", isDirectory: true)
    }

    public static var defaultFileURL: URL { supportDirectory.appendingPathComponent("network-locations.json") }

    public static var defaultSessions: NetworkSessionStore {
        NetworkSessionStore(directory: supportDirectory.appendingPathComponent("network-sessions", isDirectory: true))
    }

    struct File: Codable, Equatable {
        var version = 1
        var locations: [NetworkShare]
    }

    public var shares: [NetworkShare] { lock.withLock { stored } }

    /// Replaces the whole list after checking it.
    public func save(_ shares: [NetworkShare]) throws {
        if let (id, issue) = NetworkShare.validate(shares) { throw StoreError.invalid(id, issue) }
        try lock.withLock {
            guard !isDamaged else { throw StoreError.unreadable }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(File(locations: shares))
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            chmod(fileURL.path, 0o600)
            stored = shares
        }
    }

    /// Adds imported locations whose folder isn't already used. Returns how many were added.
    @discardableResult
    public func add(_ imported: [NetworkShare]) throws -> Int {
        var current = shares
        var folders = Set(current.map(\.mountPoint))
        var added = 0
        for share in imported where share.validate() == nil && folders.insert(share.mountPoint).inserted {
            current.append(share)
            added += 1
        }
        if added > 0 { try save(current) }
        return added
    }
}

// MARK: - Import from MountBar

public enum MountBarImport {
    /// MountBar's settings file.
    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MountBar/shares.json")
    }

    /// Reads MountBar's locations. Entries that aren't valid here are skipped.
    /// MountBar's reserved-port NFS mode needed its admin helper; Explorer mounts with normal rights,
    /// so those entries import as plain NFS (the server must allow it).
    public static func shares(from url: URL = defaultURL) throws -> [NetworkShare] {
        let data = try Data(contentsOf: url)
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap(share)
    }

    static func share(_ entry: [String: Any]) -> NetworkShare? {
        func text(_ key: String) -> String? {
            guard let value = entry[key] as? String, !value.isEmpty else { return nil }
            return value
        }
        func flag(_ key: String) -> Bool { (entry[key] as? NSNumber)?.boolValue ?? false }
        guard let name = text("name"), let proto = text("proto"), let kind = NetworkShare.Kind(rawValue: proto),
              let host = text("host"), let remote = text("remote"), let local = text("local") else { return nil }
        let share = NetworkShare(
            id: text("id").flatMap(UUID.init(uuidString:)) ?? UUID(), name: name, kind: kind, host: host,
            port: text("port").flatMap { Int($0) }, user: text("user"), remotePath: remote, localPath: local,
            group: text("group"), readOnly: !flag("rw"), sshKey: kind == .sshfs ? text("key") : nil,
            followSymlinks: kind == .sshfs && flag("follow"), usesFSKit: kind == .sshfs && flag("fskit"))
        return share.validate() == nil ? share : nil
    }
}
