import Foundation

/// 새 버전 확인. 네트워크 요청은 GitHub 최신 릴리스 API 한 곳뿐이고, 보내는 정보는 앱 이름과 버전이 든 User-Agent 뿐이다.
public enum UpdateCheck {
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/leeechsh/Explorer-for-mac/releases/latest")!
    /// 자동 확인 간격.
    public static let interval: TimeInterval = 24 * 60 * 60

    public struct Release: Equatable, Sendable {
        public let version: String
        public let pageURL: URL
        /// 릴리스에 올린 파일 이름과 내려받기 주소.
        public let assets: [String: URL]
        public init(version: String, pageURL: URL, assets: [String: URL] = [:]) {
            self.version = version
            self.pageURL = pageURL
            self.assets = assets
        }

        /// 이 Mac 에 맞는 zip 과 체크섬 파일. 둘 다 있어야 앱이 스스로 업데이트한다.
        public func updateFiles(arch: String = UpdateCheck.currentArch) -> (archive: URL, checksums: URL)? {
            guard let archive = assets[UpdateCheck.archiveName(version: version, arch: arch)],
                  let sums = assets[UpdateCheck.checksumsName] else { return nil }
            return (archive, sums)
        }
    }

    /// 릴리스 워크플로가 만드는 파일 이름 (.github/workflows/release.yml).
    public static func archiveName(version: String, arch: String) -> String { "Explorer-\(version)-\(arch).zip" }
    public static let checksumsName = "SHA256SUMS.txt"

    /// 지금 실행 중인 바이너리의 아키텍처. Rosetta 로 도는 Intel 빌드는 Intel 빌드를 받는다.
    public static var currentArch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// `shasum -a 256` 출력("해시  파일 이름")에서 파일의 SHA-256 을 찾는다. 소문자 16진수로 돌려준다.
    public static func checksum(for fileName: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            // shasum 은 바이너리 모드일 때 이름 앞에 "*" 를 붙인다.
            var name = parts[1].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            let hash = parts[0].lowercased()
            guard name == fileName, hash.count == 64, hash.allSatisfy(\.isHexDigit) else { continue }
            return hash
        }
        return nil
    }

    /// 앱이 스스로를 바꿔 끼울 수 있는 위치인가. 번들이 .app 이고, 격리 실행(App Translocation) 중이 아니며,
    /// 번들과 그 폴더에 쓸 수 있어야 한다. 아니면 릴리스 페이지를 연다.
    public static func canReplaceApp(at bundlePath: String, fileManager: FileManager = .default) -> Bool {
        let path = (bundlePath as NSString).standardizingPath
        guard path.hasSuffix(".app"), !path.contains("/AppTranslocation/") else { return false }
        let parent = (path as NSString).deletingLastPathComponent
        return fileManager.isWritableFile(atPath: parent) && fileManager.isWritableFile(atPath: path)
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
        // 내려받기는 GitHub 의 https 주소만 받는다.
        var assets: [String: URL] = [:]
        for asset in object["assets"] as? [[String: Any]] ?? [] {
            guard let name = asset["name"] as? String,
                  let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
                  url.scheme == "https", url.host == "github.com" else { continue }
            assets[name] = url
        }
        return Release(version: version, pageURL: page, assets: assets)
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

}
