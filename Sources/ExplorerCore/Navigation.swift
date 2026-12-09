import Foundation

/// Back and forward history. Same rule as browsers: visiting a new location drops the forward history.
public struct NavigationHistory: Sendable {
    public private(set) var current: URL
    public private(set) var backStack: [URL] = []
    public private(set) var forwardStack: [URL] = []
    public init(start: URL) { current = start }
    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }
    /// Revisiting the same location is not recorded.
    public mutating func visit(_ url: URL) {
        guard url.standardizedFileURL.path != current.standardizedFileURL.path else { return }
        backStack.append(current)
        current = url
        forwardStack.removeAll()
    }
    public mutating func goBack() -> URL? {
        guard let url = backStack.popLast() else { return nil }
        forwardStack.append(current)
        current = url
        return url
    }
    public mutating func goForward() -> URL? {
        guard let url = forwardStack.popLast() else { return nil }
        backStack.append(current)
        current = url
        return url
    }
}

public struct Breadcrumb: Hashable, Sendable {
    public let title: String
    public let url: URL
    public init(title: String, url: URL) { self.title = title; self.url = url }
}

public enum AddressResolver {
    /// Turns address bar input into a folder or file URL, or nil if it does not exist.
    /// Supports absolute paths, ~ and ~/x, $HOME, %USERPROFILE%, file:// URLs, backslashes (\\ → /),
    /// stripped quotes, relative paths (from base), and aliases such as Desktop, Downloads and Documents (Korean names too).
    public static func resolve(_ input: String, relativeTo base: URL) -> URL? {
        var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.count >= 2, let first = path.first, first == "\"" || first == "'", path.last == first {
            path = String(path.dropFirst().dropLast())
        }
        guard !path.isEmpty else { return nil }
        path = path.replacingOccurrences(of: "\\", with: "/")
        let home = FileManager.default.homeDirectoryForCurrentUser
        let url: URL
        if path.lowercased().hasPrefix("file://") {
            guard let file = URL(string: path), file.isFileURL,
                  file.host == nil || file.host == "" || file.host == "localhost" else { return nil }
            url = file
        } else {
            for prefix in ["%USERPROFILE%", "$HOME", "${HOME}", "~"] {
                if path.caseInsensitiveCompare(prefix) == .orderedSame ||
                    path.lowercased().hasPrefix(prefix.lowercased() + "/") {
                    path = home.path + path.dropFirst(prefix.count)
                    break
                }
            }
            let aliases = ["바탕 화면": "Desktop", "Desktop": "Desktop", "다운로드": "Downloads",
                           "Downloads": "Downloads", "문서": "Documents", "Documents": "Documents"]
            let first = String(path.prefix { $0 != "/" })
            if let alias = aliases.first(where: { $0.key.caseInsensitiveCompare(first) == .orderedSame })?.value {
                path = home.appendingPathComponent(alias).path + path.dropFirst(first.count)
            }
            url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)
        }
        let result = url.standardizedFileURL
        return FileManager.default.fileExists(atPath: result.path) ? result : nil
    }

    /// Parent folder. nil at the root ("/").
    public static func parent(of url: URL) -> URL? {
        let normalized = url.standardizedFileURL
        return normalized.path == "/" ? nil : normalized.deletingLastPathComponent()
    }

    /// Path buttons in the address bar. Under the home folder [Home, ...], elsewhere [Macintosh HD(/), ...].
    /// Under /Volumes/X, [X, ...].
    public static func breadcrumbs(for url: URL) -> [Breadcrumb] {
        let path = url.standardizedFileURL.pathComponents
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let homeParts = home.pathComponents
        var root: URL
        var result: [Breadcrumb]
        var remaining: ArraySlice<String>
        if path.starts(with: homeParts) {
            root = home
            result = [Breadcrumb(title: CL("Home"), url: root)]
            remaining = path.dropFirst(homeParts.count)
        } else if path.count >= 3 && path[1] == "Volumes" {
            root = URL(fileURLWithPath: "/Volumes").appendingPathComponent(path[2], isDirectory: true)
            result = [Breadcrumb(title: path[2], url: root)]
            remaining = path.dropFirst(3)
        } else {
            root = URL(fileURLWithPath: "/", isDirectory: true)
            result = [Breadcrumb(title: "Macintosh HD", url: root)]
            remaining = path.dropFirst()
        }
        for component in remaining {
            root.appendPathComponent(component, isDirectory: true)
            result.append(Breadcrumb(title: component, url: root))
        }
        return result
    }

    /// Text shown while editing the address bar (the full POSIX path).
    public static func displayPath(for url: URL) -> String { url.standardizedFileURL.path }
}
