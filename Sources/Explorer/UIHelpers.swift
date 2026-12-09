import AppKit
import ExplorerCore

/// Virtual locations such as "This Mac", and standard folders.
enum Location {
    /// The This Mac view. Not a file URL, so it is used only in history.
    static let thisMac = URL(string: "explorer:thismac")!

    static func isThisMac(_ url: URL) -> Bool { url.scheme == "explorer" }

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func standard(_ dir: FileManager.SearchPathDirectory) -> URL? {
        FileManager.default.urls(for: dir, in: .userDomainMask).first
    }

    static var trash: URL? { standard(.trashDirectory) }

    /// Standard folders shown in the This Mac view and the Go menu. Names are the system display names, as in Finder.
    static var standardFolders: [(title: String, url: URL)] {
        let dirs: [FileManager.SearchPathDirectory] = [
            .desktopDirectory, .documentDirectory, .downloadsDirectory,
            .picturesDirectory, .musicDirectory, .moviesDirectory,
        ]
        var urls = [applications]
        urls += dirs.compactMap { standard($0) }
        return urls.map { (FileManager.default.displayName(atPath: $0.path), $0) } + [(L("Home"), home)]
    }

    static let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)

    /// Key for comparing paths. Removes differences in a directory URL's trailing "/".
    static func key(_ url: URL) -> String { url.standardizedFileURL.path }

    static func same(_ a: URL, _ b: URL) -> Bool { key(a) == key(b) }
}

enum UI {
    static func symbol(_ name: String, _ label: String? = nil) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
    }

    /// Icon button in the command bar.
    @MainActor
    static func toolButton(_ symbolName: String, tip: String, target: AnyObject?, action: Selector) -> ThemedButton {
        let button = ThemedButton(symbol: Theme.commandSymbol(symbolName, tip), tip: tip, target: target, action: action)
        button.fixedSize = NSSize(width: 34, height: 30)
        return button
    }

    /// Round button in the address row (← → ↑ ⟳).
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

    /// Transition lengths. Frequent moves are shorter; rare transitions that change the layout a lot are a little longer.
    /// Folder move transitions come after the time to read the folder, so they are especially short.
    enum Transition {
        /// Folder moves and the "Loading" display.
        nonisolated static let navigation: TimeInterval = 0.10
        /// Tab switches. The content is usually ready already.
        nonisolated static let tab: TimeInterval = 0.10
        /// Entering and leaving the This Mac view.
        nonisolated static let content: TimeInterval = 0.14
        /// Transitions that change the whole layout, such as switching details/icon views or opening and closing the preview pane.
        nonisolated static let layout: TimeInterval = 0.14
        /// Moves again within this interval (rapid clicks, key repeat) switch at once without a crossfade.
        nonisolated static let rapidInterval: TimeInterval = 0.3
    }

    /// If this view's content changes in the next draw, ease from the old look to the new one.
    /// It is a Core Animation fade, so the GPU only blends the old and new looks without redrawing.
    /// Call in the same pass as the code that makes the change. Skipped with Reduce Motion on or when the window is off screen.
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

    /// Removes running transitions and shows the current look at once, so earlier transitions don't smear during rapid moves.
    @MainActor
    static func cancelCrossfade(_ view: NSView) {
        view.layer?.removeAnimation(forKey: "explorer.crossfade")
    }

    /// Tells whether an action is part of a rapid series. Takes the previous action time, replaces it with now, and returns true if the gap was short.
    @MainActor
    static func isRapid(since last: inout CFTimeInterval) -> Bool {
        let now = CACurrentMediaTime()
        defer { last = now }
        return now - last < Transition.rapidInterval
    }

    /// Shows a menu right below the button.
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

/// Icon looked up in the background. Only read after lookup, so it can be handed to other threads.
struct PrerenderedIcons: @unchecked Sendable {
    let images: [(String, NSImage)]
}

/// File icon cache (V10). Folders, packages, volumes and files all use the system icons, as in Finder.
/// Custom folder icons and colors set in Finder, and the symbols of standard folders (Documents, Downloads and so on) show as is.
@MainActor
final class IconCache {
    static let shared = IconCache()
    /// Icons from the system, keyed by path.
    private var cache: [String: NSImage] = [:]
    /// Icons fixed at their display size, keyed by "size|path".
    private var sized: [String: NSImage] = [:]

    /// Icon fixed at side pt. Only these are handed to views.
    /// Giving the system icon straight to an image view made Core Animation pick the 1024×1024 representation on some Macs,
    /// taking 4 MB per icon (44 MB for 11 home folder items on a new MacBook Air). This image draws the system icon at the
    /// pixel size of its spot each time, so a 16 pt icon ends up as a single 32×32 bitmap even on Retina.
    func icon(for url: URL, side: CGFloat) -> NSImage {
        let key = "\(Int(side))|\(url.path)"
        if let image = sized[key] { return image }
        let base = icon(for: url)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            base.draw(in: rect)
            return true
        }
        image.accessibilityDescription = base.accessibilityDescription
        if sized.count > 4000 { sized.removeAll() }
        sized[key] = image
        return image
    }

    /// The system icon as is. Only for places that draw at a set size (where size is given directly, like menu items).
    func icon(for url: URL) -> NSImage {
        let key = url.path
        if let image = cache[key] { return image }
        let image = NSWorkspace.shared.icon(forFile: key)
        if cache.count > 4000 { cache.removeAll() }
        cache[key] = image
        return image
    }

    func invalidate() {
        cache.removeAll()
        sized.removeAll()
    }

    /// Callers waiting on a background icon lookup, keyed by path.
    private var waiting: [String: [@MainActor (NSImage) -> Void]] = [:]

    /// Icon of a network volume without waiting on its server. Asking for the icon of a share whose server stopped answering
    /// can block for up to a minute, so an uncached one is looked up in the background: this returns a placeholder,
    /// and `update` gets the real icon at side pt when it arrives. A lookup already running is joined, not repeated.
    func remoteIcon(for url: URL, side: CGFloat, update: @escaping @MainActor (NSImage) -> Void) -> NSImage {
        let key = url.path
        if cache[key] != nil { return icon(for: url, side: side) }
        let isRunning = waiting[key] != nil
        waiting[key, default: []].append { [weak self] _ in
            if let self { update(self.icon(for: url, side: side)) }
        }
        if !isRunning {
            Task.detached(priority: .utility) {
                let icons = Self.prerender([url])
                await MainActor.run {
                    self.store(icons)
                    let image = self.cache[key] ?? NSImage()
                    for callback in self.waiting.removeValue(forKey: key) ?? [] { callback(image) }
                }
            }
        }
        let placeholder = Theme.symbol("externaldrive.connected.to.line.below", url.lastPathComponent, size: side * 0.6)
        return placeholder.withSymbolConfiguration(.init(paletteColors: [Theme.accent])) ?? placeholder
    }

    /// Adds icons looked up in advance in the background. Existing ones are kept.
    func store(_ icons: PrerenderedIcons) {
        for (key, image) in icons.images where cache[key] == nil { cache[key] = image }
    }

    /// Looking up system icons is slow because it asks Launch Services for each file. Doing it while filling the list changes names first
    /// and icons a beat later, and reused rows briefly show the previous folder's icons. So look up icons for the first visible rows
    /// in the background in advance.
    /// They are not rendered to bitmaps here. Drawing at display time is fast enough, and drawing in the background
    /// left a large rendering buffer per icon, so memory grew past 100 MB as you moved between folders.
    nonisolated static func prerender(_ urls: [URL]) -> PrerenderedIcons {
        PrerenderedIcons(images: urls.map { ($0.path, NSWorkspace.shared.icon(forFile: $0.path)) })
    }

}

@MainActor
enum Formats {
    /// Dates follow the app display language. An English app with dates in the system region format looks odd.
    static let locale: Locale = {
        switch AppLanguage.code {
        case "en": return Locale(identifier: "en_US")
        case "ko": return Locale(identifier: "ko_KR")
        default: return Locale(identifier: AppLanguage.code)
        }
    }()

    /// Windows details-view dates. Korean "2026-11-01 오후 3:24", English "11/1/2026 3:24 PM".
    /// Other languages use their own short date and time.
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

    /// Properties window dates. English is "Sunday, November 1, 2026, 3:24:05 PM".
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

    /// Size text. The decimal and thousands separators follow the app display language (Spanish "93,3 GB").
    static func humanSize(_ bytes: Int64) -> String { SizeFormatter.humanSize(bytes, locale: locale) }

    static func dateString(_ date: Date?) -> String { date.map { Formats.date.string(from: $0) } ?? "" }

    static func bytes(_ value: Int64) -> String {
        number.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    /// With extensions hidden (V5), drop the extension from the file name.
    static func displayName(_ item: FileItem, showExtensions: Bool) -> String {
        if showExtensions || item.isNavigable || item.fileExtension.isEmpty { return item.name }
        let base = (item.name as NSString).deletingPathExtension
        return base.isEmpty ? item.name : base
    }

    /// "Folder" column in search results. Paths under home are shortened to ~.
    static func folderPath(_ url: URL) -> String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
}

/// Background work cancel flag.
final class CancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}
