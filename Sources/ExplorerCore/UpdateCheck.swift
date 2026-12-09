import Foundation

/// New version check. The only network request goes to the GitHub latest release API, and the only data sent is a User-Agent with the app name and version.
public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/leeechsh/Explorer-for-mac/releases/latest")!
    /// Interval between automatic checks.
    public static let interval: TimeInterval = 24 * 60 * 60

    public struct Release: Equatable, Sendable {
        public let version: String
        public let pageURL: URL
        /// File names and download addresses attached to a release.
        public let assets: [String: URL]
        public init(version: String, pageURL: URL, assets: [String: URL] = [:]) {
            self.version = version
            self.pageURL = pageURL
            self.assets = assets
        }

        /// The zip and checksum file for this Mac. The app updates itself only when both exist.
        public func updateFiles(arch: String = UpdateCheck.currentArch) -> (archive: URL, checksums: URL)? {
            guard let archive = assets[UpdateCheck.archiveName(version: version, arch: arch)],
                  let sums = assets[UpdateCheck.checksumsName] else { return nil }
            return (archive, sums)
        }
    }

    /// File names the release workflow produces (.github/workflows/release.yml).
    public static func archiveName(version: String, arch: String) -> String { "Explorer-\(version)-\(arch).zip" }
    public static let checksumsName = "SHA256SUMS.txt"

    /// Architecture of the running binary. An Intel build running under Rosetta gets the Intel build.
    public static var currentArch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// Finds a file's SHA-256 in `shasum -a 256` output ("hash  file name"). Returns lowercase hex.
    public static func checksum(for fileName: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            // In binary mode shasum puts "*" before the name.
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            let hash = parts[0].lowercased()
            guard name == fileName, hash.count == 64, hash.allSatisfy(\.isHexDigit) else { continue }
            return hash
        }
        return nil
    }

    /// Whether the app can swap itself out in place: the bundle is a .app, not running translocated (App Translocation),
    /// and the bundle and its folder are writable. Otherwise the release page opens.
    public static func canReplaceApp(at bundlePath: String, fileManager: FileManager = .default) -> Bool {
        let path = (bundlePath as NSString).standardizingPath
        guard path.hasSuffix(".app"), !path.contains("/AppTranslocation/") else { return false }
        let parent = (path as NSString).deletingLastPathComponent
        return fileManager.isWritableFile(atPath: parent) && fileManager.isWritableFile(atPath: path)
    }

    /// Compares numerically, as in "1.2.10" vs "1.2.9". A leading "v" and trailing tails such as "-beta" are ignored.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = components(candidate), b = components(current)
        guard !a.isEmpty, !b.isEmpty else { return false }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    static func components(_ version: String) -> [Int] {
        var text = version.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        let core = text.prefix { $0.isNumber || $0 == "." }
        // Empty parts, as in "1..3" or "1.", are not a version.
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return [] }
        return parts.map { Int($0) ?? 0 }
    }

    /// Takes the version and release page from a GitHub release API response. Drafts and prereleases are ignored.
    public static func parse(_ data: Data) -> Release? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String,
              let page = (object["html_url"] as? String).flatMap(URL.init(string:)),
              // Only open GitHub https addresses as the release page.
              page.scheme == "https", page.host == "github.com",
              object["draft"] as? Bool != true, object["prerelease"] as? Bool != true,
              !components(tag).isEmpty else { return nil }
        var version = tag
        if version.first == "v" || version.first == "V" { version.removeFirst() }
        // Only download from GitHub https addresses.
        var assets: [String: URL] = [:]
        for asset in object["assets"] as? [[String: Any]] ?? [] {
            guard let name = asset["name"] as? String,
                  let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  url.scheme == "https", url.host == "github.com" else { continue }
            assets[name] = url
        }
        return Release(version: version, pageURL: page, assets: assets)
    }

    /// Whether an automatic check is due.
    public static func isDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        // If the clock went backward, check again.
        return now.timeIntervalSince(lastCheck) >= interval || now < lastCheck
    }

    /// Fetches the latest release. nil on failure.
    public static func fetchLatest(currentVersion: String, session: URLSession = .shared) async -> Release? {
        var request = URLRequest(url: latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ExplorerForMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }

}
