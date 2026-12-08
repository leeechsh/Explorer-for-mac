import AppKit
import ExplorerCore

/// "내 Mac" 같은 가상 위치와 표준 폴더.
enum Location {
    /// 내 Mac 화면. 파일 URL 이 아니므로 기록에만 쓰인다.
    static let thisMac = URL(string: "explorer:thismac")!

    static func isThisMac(_ url: URL) -> Bool { url.scheme == "explorer" }

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func standard(_ dir: FileManager.SearchPathDirectory) -> URL? {
        FileManager.default.urls(for: dir, in: .userDomainMask).first
    }

    static var trash: URL? { standard(.trashDirectory) }

    /// 내 Mac 화면과 이동 메뉴에 보이는 표준 폴더. 이름은 Finder 와 같은 시스템 표시 이름이다.
    static var standardFolders: [(title: String, url: URL)] {
        let dirs: [FileManager.SearchPathDirectory] = [
            .desktopDirectory, .documentDirectory, .downloadsDirectory,
            .picturesDirectory, .musicDirectory, .moviesDirectory,
        ]
        var urls = [applications]
        urls += dirs.compactMap { standard($0) }
        return urls.map { (FileManager.default.displayName(atPath: $0.path), $0) } + [(L("홈"), home)]
    }

    static let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)

    /// 경로 비교용 키. 디렉터리 URL 의 끝 "/" 차이를 없앤다.
    static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    static func same(_ a: URL, _ b: URL) -> Bool { key(a) == key(b) }
}

enum UI {
    static func symbol(_ name: String, _ label: String? = nil) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
    }

    /// 명령 모음의 아이콘 버튼.
    @MainActor
    static func toolButton(_ symbolName: String, tip: String, target: AnyObject?, action: Selector) -> ThemedButton {
        let button = ThemedButton(symbol: Theme.commandSymbol(symbolName, tip), tip: tip, target: target, action: action)
        button.fixedSize = NSSize(width: 34, height: 30)
        return button
    }

    /// 주소 줄의 원형 버튼 (← → ↑ ⟳).
    @MainActor
    static func circleButton(_ symbolName: String, tip: String, target: AnyObject?, action: Selector) -> ThemedButton {
        let button = ThemedButton(symbol: Theme.symbol(symbolName, tip, size: 14), tip: tip, target: target, action: action)
        button.shape = .circle
        button.fixedSize = NSSize(width: 32, height: 32)
        return button
    }

    @MainActor
    static func label(_ text: String = "", size: CGFloat = NSFont.systemFontSize, bold: Bool = false,
                      color: NSColor? = nil) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        field.textColor = color ?? Theme.primaryText
        field.lineBreakMode = .byTruncatingTail
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    /// 화면 전환 길이. 자주 하는 이동일수록 짧게, 배치가 크게 바뀌는 드문 전환은 조금 길게 둔다.
    /// 폴더 이동의 전환은 폴더를 읽는 시간 뒤에 붙으므로 특히 짧게 둔다.
    enum Transition {
        /// 폴더 이동과 "불러오는 중" 표시.
        nonisolated static let navigation: TimeInterval = 0.12
        /// 탭 전환. 내용이 대개 이미 준비되어 있다.
        nonisolated static let tab: TimeInterval = 0.10
        /// 내 Mac 화면 들어가고 나가기.
        nonisolated static let content: TimeInterval = 0.16
        /// 자세히·아이콘 보기 전환, 미리 보기 창 열고 닫기처럼 배치 전체가 바뀌는 전환.
        nonisolated static let layout: TimeInterval = 0.20
        /// 이 간격 안에 다시 옮기면(연달아 누르기, 키 반복) 섞지 않고 바로 바꾼다.
        nonisolated static let rapidInterval: TimeInterval = 0.3
    }

    /// 다음 그리기에서 이 뷰의 내용이 바뀌면 이전 모습에서 새 모습으로 부드럽게 바꾼다.
    /// Core Animation 의 페이드 전환이라 이전·새 모습을 GPU 가 섞을 뿐 다시 그리지 않는다.
    /// 바꾸는 코드와 같은 차례에 부른다. 동작 줄이기를 켰거나 창이 화면에 없으면 하지 않는다.
    @MainActor
    static func crossfade(_ view: NSView, duration: TimeInterval = Transition.content) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              view.window?.isVisible == true, view.window?.occlusionState.contains(.visible) == true else { return }
        view.wantsLayer = true
        guard let layer = view.layer else { return }
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(transition, forKey: "explorer.crossfade")
    }

    /// 진행 중인 전환을 거두어 지금 모습을 바로 보인다. 연달아 옮길 때 이전 전환이 남아 번지지 않게 한다.
    @MainActor
    static func cancelCrossfade(_ view: NSView) {
        view.layer?.removeAnimation(forKey: "explorer.crossfade")
    }

    /// 연달아 하는 조작인지 가린다. 직전 조작 시각을 받아 이번 시각으로 바꾸고, 간격이 짧았으면 true.
    @MainActor
    static func isRapid(since last: inout CFTimeInterval) -> Bool {
        let now = CACurrentMediaTime()
        defer { last = now }
        return now - last < Transition.rapidInterval
    }

    /// 버튼 바로 아래에 메뉴를 띄운다.
    @MainActor
    static func popUp(_ menu: NSMenu, below view: NSView) {
        let y = view.isFlipped ? view.bounds.height + 2 : -2
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: view)
    }

    @MainActor
    static func pin(_ child: NSView, to parent: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
            child.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

/// 백그라운드에서 그린 아이콘. 다 그린 뒤에는 읽기만 하므로 다른 스레드로 넘겨도 된다.
struct PrerenderedIcons: @unchecked Sendable {
    let images: [(String, NSImage)]
}

/// 파일 아이콘 캐시 (V10). 폴더·패키지·볼륨·파일 모두 Finder 와 같은 시스템 아이콘을 쓴다.
/// 사용자가 Finder 에서 정한 폴더 아이콘·색과 표준 폴더(문서·다운로드 등)의 기호도 그대로 보인다.
@MainActor
final class IconCache {
    static let shared = IconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for url: URL) -> NSImage {
        let key = url.path
        if let image = cache[key] { return image }
        let image = NSWorkspace.shared.icon(forFile: key)
        if cache.count > 4000 { cache.removeAll() }
        cache[key] = image
        return image
    }

    func invalidate() { cache.removeAll() }

    /// 백그라운드에서 미리 그린 아이콘을 넣는다. 이미 있는 것은 그대로 둔다.
    func store(_ icons: PrerenderedIcons) {
        for (key, image) in icons.images where cache[key] == nil { cache[key] = image }
    }

    /// 시스템 아이콘은 처음 그릴 때 따로 렌더링된다. 그 사이 목록은 이름만 바뀌고 아이콘은 한 박자 늦게,
    /// 다시 쓰는 줄에서는 이전 폴더의 아이콘이 잠깐 보인다. 처음 보이는 줄의 아이콘을 백그라운드에서 미리 그려 둔다.
    nonisolated static func prerender(_ urls: [URL], side: CGFloat) -> PrerenderedIcons {
        var images: [(String, NSImage)] = []
        for url in urls {
            let image = NSWorkspace.shared.icon(forFile: url.path)
            var rect = NSRect(x: 0, y: 0, width: side * 2, height: side * 2)
            _ = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            images.append((url.path, image))
        }
        return PrerenderedIcons(images: images)
    }

}

@MainActor
enum Formats {
    /// 날짜는 앱 표시 언어를 따른다. 앱이 영어로 떠 있는데 날짜만 시스템 지역 형식이면 어색하다.
    static let locale: Locale = {
        switch AppLanguage.code {
        case "en": return Locale(identifier: "en_US")
        case "ko": return Locale(identifier: "ko_KR")
        default: return Locale(identifier: AppLanguage.code)
        }
    }()

    /// Windows 자세히 보기 식 날짜. 한국어 "2026-11-01 오후 3:24", 영어 "11/1/2026 3:24 PM".
    /// 그 밖의 언어는 그 언어의 짧은 날짜와 시각.
    static let date: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        switch AppLanguage.code {
        case "en": f.dateFormat = "M/d/yyyy h:mm a"
        case "ko": f.dateFormat = "yyyy-MM-dd a h:mm"
        default: f.setLocalizedDateFormatFromTemplate("yMdjmm")
        }
        return f
    }()

    /// 속성 창 날짜. 영어는 "Sunday, November 1, 2026, 3:24:05 PM".
    static let longDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = locale
        switch AppLanguage.code {
        case "en": f.dateFormat = "EEEE, MMMM d, yyyy, h:mm:ss a"
        case "ko": f.dateFormat = "yyyy년 M월 d일 EEEE, a h:mm:ss"
        default: f.setLocalizedDateFormatFromTemplate("yMMMMdEEEEjmmss")
        }
        return f
    }()

    static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        return f
    }()

    /// 크기 표기. 소수점과 천 단위 구분 기호가 앱 표시 언어를 따른다 (스페인어 "93,3 GB").
    static func humanSize(_ bytes: Int64) -> String { SizeFormatter.humanSize(bytes, locale: locale) }

    static func dateString(_ date: Date?) -> String { date.map { Formats.date.string(from: $0) } ?? "" }

    static func bytes(_ value: Int64) -> String {
        number.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// 확장자 표시 끔(V5)이면 파일 이름에서 확장자를 뺀다.
    static func displayName(_ item: FileItem, showExtensions: Bool) -> String {
        if showExtensions || item.isNavigable || item.fileExtension.isEmpty { return item.name }
        let base = (item.name as NSString).deletingPathExtension
        return base.isEmpty ? item.name : base
    }

    /// 검색 결과의 "폴더" 열. 홈 아래는 ~ 로 줄인다.
    static func folderPath(_ url: URL) -> String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

/// 백그라운드 작업 취소 플래그.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}
