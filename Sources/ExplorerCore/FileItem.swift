import Foundation
import UniformTypeIdentifiers

/// 목록에 표시되는 파일/폴더 한 항목.
public struct FileItem: Hashable, Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    /// .app 같은 번들. 탐색기에서는 파일처럼 취급한다(더블클릭 시 실행).
    public let isPackage: Bool
    public let isHidden: Bool
    public let isSymlink: Bool
    /// 파일 크기(바이트). 폴더는 nil.
    public let size: Int64?
    public let dateModified: Date?
    public let dateCreated: Date?
    /// "파일 폴더", "PNG 파일", "텍스트 문서" 같은 Windows 식 형식 설명.
    public let typeDescription: String
    /// 소문자 확장자, 없으면 "".
    public let fileExtension: String

    public init(url: URL, name: String, isDirectory: Bool, isPackage: Bool, isHidden: Bool,
                isSymlink: Bool, size: Int64?, dateModified: Date?, dateCreated: Date?,
                typeDescription: String, fileExtension: String) {
        self.url = url; self.name = name; self.isDirectory = isDirectory; self.isPackage = isPackage
        self.isHidden = isHidden; self.isSymlink = isSymlink; self.size = size
        self.dateModified = dateModified; self.dateCreated = dateCreated
        self.typeDescription = typeDescription; self.fileExtension = fileExtension
    }

    /// 폴더처럼 들어갈 수 있는 항목인가 (디렉터리이면서 패키지가 아님).
    public var isNavigable: Bool { isDirectory && !isPackage }

    /// 디스크에서 메타데이터를 읽어 만든다. 심볼릭 링크는 대상의 종류를 따른다.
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
            typeDescription: directory && !package ? CL("파일 폴더") : (type?.localizedDescription ?? CL("파일")),
            fileExtension: ext
        )
    }
}

extension FileItem {
    /// 같은 경로의 새 URL. resourceValues 로 읽은 값은 URL 객체에 캐시로 붙어 항목마다 약 0.75 KB 를 차지한다.
    /// 필요한 값은 이미 FileItem 에 옮겼으니 캐시 없는 URL 을 들고 있는다 (2만 개 폴더에서 약 15 MB).
    static func uncached(_ url: URL) -> URL {
        URL(fileURLWithPath: url.path, isDirectory: url.hasDirectoryPath)
    }
}

public enum DirectoryLister {
    /// 폴더의 직속 항목. showHidden=false 면 숨김(점 파일, hidden 플래그) 제외.
    /// 링크로 연 폴더는 대상 폴더를 읽되, 항목 경로는 링크 경로 아래에 둔다(주소 표시줄이 링크 경로를 유지).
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

/// contentsOfDirectory(at:) 와 enumerator(at:) 는 마지막 경로 요소가 폴더 링크이면
/// 따라가지 않는다(ENOTDIR 또는 빈 결과). 대상 경로로 읽고, 결과를 원래 경로로 되돌린다.
struct SymlinkLocation {
    let requested: URL
    let resolved: URL

    init(_ url: URL) {
        requested = url.standardizedFileURL
        resolved = Self.resolve(requested)
    }

    /// 링크를 끝까지 따라간 실제 경로. 대상이 없거나 순환이면 원래 URL.
    /// resolvingSymlinksInPath 는 /private 를 떼어 /tmp, /var, /etc 같은 링크로 되돌려 놓으므로 쓰지 않는다.
    static func resolve(_ url: URL) -> URL {
        guard let pointer = realpath(url.path, nil) else { return url }
        defer { free(pointer) }
        return URL(fileURLWithPath: String(cString: pointer))
    }

    /// resolved 아래의 URL 을 requested 아래의 같은 상대 경로로 바꾼다.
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
