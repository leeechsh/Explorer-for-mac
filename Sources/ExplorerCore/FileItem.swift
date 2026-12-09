import Foundation
import UniformTypeIdentifiers

/// One file or folder shown in the list.
public struct FileItem: Hashable, Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    /// A bundle such as .app. Explorer treats it like a file (double-click runs it).
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    /// File size in bytes. nil for folders.
    public let size: Int64?
    public let dateModified: Date?
    public let dateCreated: Date?
    /// Windows-style type description such as "File folder", "PNG File" or "Text Document".
    public let typeDescription: String
    /// Lowercase extension, or "" if there is none.
    public let fileExtension: String

    public init(url: URL, name: String, isDirectory: Bool, isPackage: Bool, isHidden: Bool,
                isSymlink: Bool, size: Int64?, dateModified: Date?, dateCreated: Date?,
                typeDescription: String, fileExtension: String) {
        self.url = url; self.name = name; self.isDirectory = isDirectory; self.isPackage = isPackage
        self.isHidden = isHidden; self.isSymlink = isSymlink; self.size = size
        self.dateModified = dateModified; self.dateCreated = dateCreated
        self.typeDescription = typeDescription; self.fileExtension = fileExtension
    }

    /// Whether the item can be entered like a folder (a directory that is not a package).
    public var isNavigable: Bool { isDirectory && !isPackage }

    /// Builds the item from metadata on disk. Symbolic links take the kind of their target.
    public static func load(_ url: URL) throws -> FileItem {
        let url = url.standardizedFileURL
        let own = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isHiddenKey])
        let target = own.isSymbolicLink == true ? SymlinkLocation.resolve(url) : url
        let values = try target.resourceValues(forKeys: [
            .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey,
            .creationDateKey, .contentTypeKey
        ])
        let directory = values.isDirectory == true
        let package = values.isPackage == true
        let ext = url.pathExtension.lowercased()
        let type = values.contentType ?? UTType(filenameExtension: ext)
        return FileItem(
            url: uncached(url), name: url.lastPathComponent, isDirectory: directory, isPackage: package,
            isHidden: own.isHidden == true || url.lastPathComponent.hasPrefix("."),
            isSymlink: own.isSymbolicLink == true,
            size: directory ? nil : values.fileSize.map(Int64.init),
            dateModified: values.contentModificationDate, dateCreated: values.creationDate,
            typeDescription: directory && !package ? CL("File folder") : (type?.localizedDescription ?? CL("File")),
            fileExtension: ext
        )
    }
}

extension FileItem {
    /// A fresh URL for the same path. Values read with resourceValues stay cached on the URL object, about 0.75 KB per item.
    /// The values needed are already copied into FileItem, so keep a URL without the cache (about 15 MB in a 20,000-item folder).
    static func uncached(_ url: URL) -> URL {
        URL(fileURLWithPath: url.path, isDirectory: url.hasDirectoryPath)
    }
}

public enum DirectoryLister {
    /// Direct children of a folder. With showHidden=false, hidden items (dot files, the hidden flag) are left out.
    /// A folder opened through a link reads the target folder but keeps item paths under the link path (the address bar keeps the link path).
    public static func contents(of url: URL, showHidden: Bool) throws -> [FileItem] {
        let location = SymlinkLocation(url)
        let urls = try FileManager.default.contentsOfDirectory(
            at: location.resolved, includingPropertiesForKeys: [.isHiddenKey, .isDirectoryKey],
            options: showHidden ? [] : [.skipsHiddenFiles]
        )
        return try urls.map { try FileItem.load(location.requested.appendingPathComponent($0.lastPathComponent)) }
            .filter { showHidden || !$0.isHidden }
    }
}

/// contentsOfDirectory(at:) and enumerator(at:) do not follow a folder link in the last path component
/// (ENOTDIR or an empty result). Read the target path, then map the results back to the original path.
struct SymlinkLocation {
    let requested: URL
    let resolved: URL

    init(_ url: URL) {
        requested = url.standardizedFileURL
        resolved = Self.resolve(requested)
    }

    /// The real path after following every link. The original URL if the target is missing or the links loop.
    /// resolvingSymlinksInPath strips /private and turns paths back into links such as /tmp, /var and /etc, so it is not used.
    static func resolve(_ url: URL) -> URL {
        guard let pointer = realpath(url.path, nil) else { return url }
        defer { free(pointer) }
        return URL(fileURLWithPath: String(cString: pointer))
    }

    /// Maps a URL under resolved to the same relative path under requested.
    func mapped(_ url: URL) -> URL {
        guard requested.path != resolved.path else { return url }
        let base = resolved.path == "/" ? "/" : resolved.path + "/"
        // FileManager can report the same tree with or without /private (e.g. /var ↔ /private/var).
        for prefix in [base, "/private" + base] where url.path.hasPrefix(prefix) {
            return requested.appendingPathComponent(String(url.path.dropFirst(prefix.count)))
        }
        return url
    }
}
