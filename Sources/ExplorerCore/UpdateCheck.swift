import Foundation

/// 새 버전 확인. 네트워크 요청은 GitHub 최신 릴리스 API 한 곳뿐이고, 보내는 정보는 앱 이름과 버전이 든 User-Agent 뿐이다.
public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/leeechsh/Explorer-for-mac/releases/latest")!
    /// 자동 확인 간격.
    public static let interval: TimeInterval = 24 * 60 * 60

    public struct Release: Equatable, Sendable {
        public let version: String
        public let pageURL: URL
        public init(version: String, pageURL: URL) {
            self.version = version
            self.pageURL = pageURL
        }
    }

    /// "1.2.10" 과 "1.2.9" 처럼 숫자 단위로 비교한다. 앞의 "v" 와 뒤의 "-beta" 같은 꼬리는 무시한다.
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
        // "1..3" 이나 "1." 처럼 빈 구간이 있으면 버전으로 보지 않는다.
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty }) else { return [] }
        return parts.map { Int($0) ?? 0 }
    }

    /// GitHub 릴리스 API 응답에서 버전과 릴리스 페이지를 꺼낸다. 초안이나 사전 릴리스는 무시한다.
    public static func parse(_ data: Data) -> Release? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String,
              let page = (object["html_url"] as? String).flatMap(URL.init(string:)),
              // 릴리스 페이지는 GitHub 의 https 주소만 연다.
              page.scheme == "https", page.host == "github.com",
              object["draft"] as? Bool != true, object["prerelease"] as? Bool != true,
              !components(tag).isEmpty else { return nil }
        var version = tag
        if version.first == "v" || version.first == "V" { version.removeFirst() }
        return Release(version: version, pageURL: page)
    }

    /// 자동 확인을 할 때가 됐는가.
    public static func isDue(lastCheck: Date?, now: Date = Date()) -> Bool {
        guard let lastCheck else { return true }
        // 시계가 뒤로 갔으면 다시 확인한다.
        return now.timeIntervalSince(lastCheck) >= interval || now < lastCheck
    }

    /// 최신 릴리스를 받아 온다. 실패하면 nil.
    public static func fetchLatest(currentVersion: String, session: URLSession = .shared) async -> Release? {
        var request = URLRequest(url: latestReleaseURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ExplorerForMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data)
    }

    /// Homebrew cask 로 설치했는가. 그렇다면 brew 로 업데이트하도록 안내한다.
    /// cask 는 앱을 /Applications 에 둔다. 다른 곳에서 실행 중인 복사본은 brew 로 업데이트되지 않으므로 아니라고 본다.
    public static func isHomebrewInstall(bundlePath: String = Bundle.main.bundlePath,
                                         fileManager: FileManager = .default) -> Bool {
        guard (bundlePath as NSString).standardizingPath == "/Applications/Explorer.app" else { return false }
        return ["/opt/homebrew/Caskroom/explorer-for-mac", "/usr/local/Caskroom/explorer-for-mac"]
            .contains { fileManager.fileExists(atPath: $0) }
    }

    public static let homebrewCommand = "brew upgrade --cask explorer-for-mac"
}
