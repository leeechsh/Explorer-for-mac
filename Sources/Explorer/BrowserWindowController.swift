import AppKit

/// One Explorer window. Tabs (N8) are not macOS window tabs but our own tab strip (TabStripView) and one BrowserViewController per tab.
/// The title bar is transparent and the tab strip sits in its place. The traffic lights move to the tab strip's vertical center.
@MainActor
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    let tabs: BrowserTabsController
    var onClose: (() -> Void)?

    convenience init(url: URL) {
        self.init(browsers: [BrowserViewController(url: url)])
    }

    /// Also used to build a new window from a tab torn off another window.
    init(browsers: [BrowserViewController], frame: NSRect? = nil) {
        tabs = BrowserTabsController(browsers: browsers)
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 720),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                   backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.tabbingMode = .disallowed
        window.backgroundColor = Theme.windowBackground
        window.contentViewController = tabs
        window.setContentSize(NSSize(width: 1180, height: 720))
        window.contentMinSize = NSSize(width: 640, height: 400)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.setFrameAutosaveName("ExplorerBrowserWindow")
        if let frame {
            window.setFrame(frame, display: false)
        } else if !window.setFrameUsingName("ExplorerBrowserWindow") {
            window.center()
        }
        cascadeIfNeeded(window)
        tabs.onLayout = { [weak self] in self?.positionTrafficLights() }
        // When AppKit lays out the title bar again (window shown, title or represented file changed, appearance changed and so on), the traffic lights
        // go back to their default place. Moving them on the next pass would draw that place once and flicker, so move them right where the frame changes.
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        let container = buttons.first?.superview?.superview
        for view in buttons + [container].compactMap({ $0 }) {
            view.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(titlebarFrameChanged(_:)),
                                                   name: NSView.frameDidChangeNotification, object: view)
        }
    }

    private var isPositioningTrafficLights = false
    /// AppKit moved the buttons again during our move. Align once more.
    private var trafficLightsMovedDuringPass = false
    private var trafficLightsCheckScheduled = false

    @objc private func titlebarFrameChanged(_ note: Notification) {
        // Dropping notifications sent during our move would leave a button AppKit moved meanwhile (the zoom button, say) in its default place.
        guard !isPositioningTrafficLights else { trafficLightsMovedDuringPass = true; return }
        positionTrafficLights()
        // AppKit may move them again within the same layout after the notification, so check once more on the next pass.
        guard !trafficLightsCheckScheduled else { return }
        trafficLightsCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.trafficLightsCheckScheduled = false
            self?.positionTrafficLights()
        }
    }

    override func showWindow(_ sender: Any?) {
        // The first tab was shown before joining the window, so it could not take focus. Showing the window as is lets AppKit give focus to
        // the search field, first in the key view loop; the field widens, then shrinks again when focus moves to the file list.
        if let window, window.firstResponder === window { tabs.selectedBrowser?.restoreFocus() }
        super.showWindow(sender)
        positionTrafficLights()
        DispatchQueue.main.async { [weak self] in self?.positionTrafficLights() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func windowWillClose(_ notification: Notification) {
        tabs.tearDownAll()
        onClose?()
        // AppKit holds closed window objects for a while (NSApp's previous key window and so on). Detach the contents after closing
        // so the window does not keep holding the tab controller and every tab's view. Only an empty window shell remains.
        if let window = notification.object as? NSWindow {
            DispatchQueue.main.async { window.contentViewController = nil }
        }
        MemoryRelief.schedule()
    }

    func windowDidResize(_ notification: Notification) { positionTrafficLights() }
    func windowDidExitFullScreen(_ notification: Notification) { positionTrafficLights() }
    func windowDidBecomeKey(_ notification: Notification) { positionTrafficLights() }

    func windowWillEnterFullScreen(_ notification: Notification) { tabs.setFullScreen(true) }
    func windowWillExitFullScreen(_ notification: Notification) { tabs.setFullScreen(false) }

    /// Lowers the traffic lights to the tab strip's vertical center. AppKit puts them back whenever it lays out the title bar,
    /// so this runs again on every resize.
    func positionTrafficLights() {
        guard let window, !window.styleMask.contains(.fullScreen), !isPositioningTrafficLights,
              let close = window.standardWindowButton(.closeButton),
              let titlebar = close.superview, let container = titlebar.superview else { return }
        // Frames changed here send notifications too. Keep those from re-entering, but if a button moved again meanwhile,
        // align again (a few times at most) until all of them settle.
        isPositioningTrafficLights = true
        defer { isPositioningTrafficLights = false }
        for _ in 0..<4 {
            trafficLightsMovedDuringPass = false
            layoutTrafficLights(window: window, titlebar: titlebar, container: container)
            if !trafficLightsMovedDuringPass { break }
        }
    }

    private func layoutTrafficLights(window: NSWindow, titlebar: NSView, container: NSView) {
        let stripHeight = Theme.Metric.tabStripHeight
        let centerFromTop = TabStripView.tabCenterFromTop
        var containerFrame = container.frame
        if containerFrame.height != stripHeight {
            containerFrame.size.height = stripHeight
            containerFrame.origin.y = window.frame.height - stripHeight
            container.frame = containerFrame
            titlebar.frame = container.bounds
        }
        let buttons: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        for (index, type) in buttons.enumerated() {
            guard let button = window.standardWindowButton(type) else { continue }
            var frame = button.frame
            let height = frame.height
            frame.origin.y = titlebar.isFlipped ? centerFromTop - height / 2
                : titlebar.bounds.height - centerFromTop - height / 2
            frame.origin.x = 14 + CGFloat(index) * 20
            if button.frame != frame { button.frame = frame }
        }
    }

    private func cascadeIfNeeded(_ window: NSWindow) {
        let others = NSApp.windows.filter { $0 !== window && $0.isVisible && $0.browserTabs != nil }
        if let last = others.last, last.frame.origin == window.frame.origin {
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: last.frame.minX, y: last.frame.maxY)))
        }
    }
}

/// Explorer window that can become key without a title bar.
@MainActor
final class BrowserWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension NSWindow {
    /// The tab manager, if this is an Explorer window.
    @MainActor var browserTabs: BrowserTabsController? { contentViewController as? BrowserTabsController }
    /// Active tab of an Explorer window.
    @MainActor var activeBrowser: BrowserViewController? { browserTabs?.selectedBrowser }
}

/// The tabs of one window. Each tab has its own BrowserViewController, so history (N1) and state are per tab.
/// Only the active tab's view is attached to the window; the rest stay detached.
/// "Close Tab" (Cmd+W) and tab switching menus reach this controller before the window in the responder chain.
@MainActor
final class BrowserTabsController: NSViewController, NSMenuItemValidation {
    private(set) var browsers: [BrowserViewController] = []
    private(set) var selectedIndex = 0
    private let strip = TabStripView()
    private let stripBackground = MicaView(tintAlpha: 0.88, color: Theme.tabStripBackground)
    private let container = NSView()
    /// The window closed and every tab was cleaned up. Used to avoid asking questions in a closed window (R3).
    private(set) var isClosed = false
    var onLayout: (() -> Void)?

    var selectedBrowser: BrowserViewController? {
        browsers.indices.contains(selectedIndex) ? browsers[selectedIndex] : nil
    }

    init(browsers: [BrowserViewController]) {
        super.init(nibName: nil, bundle: nil)
        for browser in browsers { attach(browser) }
        self.browsers = browsers
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = TabsRootView(frame: NSRect(x: 0, y: 0, width: 1180, height: 720))
        root.onLayout = { [weak self] in self?.onLayout?() }
        view = root
        for subview in [stripBackground, strip, container] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            stripBackground.topAnchor.constraint(equalTo: view.topAnchor),
            stripBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stripBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stripBackground.heightAnchor.constraint(equalToConstant: Theme.Metric.tabStripHeight),
            strip.topAnchor.constraint(equalTo: view.topAnchor),
            strip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.heightAnchor.constraint(equalToConstant: Theme.Metric.tabStripHeight),
            container.topAnchor.constraint(equalTo: strip.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        strip.onSelect = { [weak self] index in self?.select(index) }
        strip.onClose = { [weak self] index in self?.closeTab(at: index) }
        strip.onNew = { [weak self] in self?.newTab() }
        strip.onMove = { [weak self] from, to in self?.moveTab(from: from, to: to) }
        showSelected(focus: false)
    }

    // MARK: Adding and removing tabs

    private func attach(_ browser: BrowserViewController) {
        addChild(browser)
        browser.onChromeChange = { [weak self] browser in self?.browserChromeChanged(browser) }
    }

    func addTab(_ browser: BrowserViewController, after index: Int? = nil) {
        attach(browser)
        let position = min((index ?? browsers.count - 1) + 1, browsers.count)
        browsers.insert(browser, at: position)
        select(position)
    }

    /// Detaches a tab without tearing it down. Used to move it to another window.
    func detach(_ browser: BrowserViewController) {
        guard let index = browsers.firstIndex(where: { $0 === browser }) else { return }
        let wasSelected = index == selectedIndex
        cancelHibernation(of: browser)
        // A released tab has no view. Touching view would build a new one.
        browser.viewIfLoaded?.removeFromSuperview()
        browser.removeFromParent()
        browser.onChromeChange = nil
        browsers.remove(at: index)
        if index < selectedIndex || (wasSelected && selectedIndex >= browsers.count) {
            selectedIndex = max(0, selectedIndex - 1)
        }
        if browsers.isEmpty {
            reloadStrip()
        } else if wasSelected {
            showSelected(focus: true)
        } else {
            reloadStrip()
        }
    }

    /// Closes one tab. Its watching and search stop; file operations already started run to the end (R1).
    /// Closes the window if it was the last tab.
    func closeTab(at index: Int) {
        guard browsers.indices.contains(index) else { return }
        guard browsers.count > 1 else {
            view.window?.performClose(nil)
            return
        }
        let browser = browsers[index]
        detach(browser)
        browser.tearDown()
        MemoryRelief.schedule()
    }

    func tearDownAll() {
        guard !isClosed else { return }
        isClosed = true
        for timer in hibernationTimers.values { timer.invalidate() }
        hibernationTimers = [:]
        for browser in browsers { browser.tearDown() }
    }

    private func newTab() {
        AppDelegate.shared.openTab(in: view.window, at: selectedBrowser?.currentURL ?? Location.home)
    }

    private func moveTab(from: Int, to: Int) {
        guard browsers.indices.contains(from), browsers.indices.contains(to), from != to else { return }
        let selected = selectedBrowser
        let browser = browsers.remove(at: from)
        browsers.insert(browser, at: to)
        if let selected, let index = browsers.firstIndex(where: { $0 === selected }) { selectedIndex = index }
        reloadStrip()
    }

    // MARK: Selection

    func select(_ index: Int) {
        guard browsers.indices.contains(index) else { return }
        if index == selectedIndex, selectedBrowser?.view.superview === container {
            reloadStrip()
            return
        }
        // Remember the input focus of the tab being left and restore it on return.
        selectedBrowser?.saveFocus()
        selectedIndex = index
        showSelected(focus: true)
    }

    /// Bumped to cancel a pending new-tab reveal.
    private var revealGeneration = 0
    /// Shows the new tab and detaches the previous view. Runs once, on whichever comes first: the folder finishes reading or 0.25 s pass.
    private var pendingReveal: (() -> Void)?

    private func reveal(_ generation: Int) {
        guard generation == revealGeneration, let action = pendingReveal else { return }
        revealGeneration += 1
        pendingReveal = nil
        action()
    }

    /// When the tab last changed. Rapid switching, as when holding ⌃Tab, switches at once without a crossfade.
    private var lastTabSwapAt: CFTimeInterval = 0

    private func fadeTabSwap() {
        if UI.isRapid(since: &lastTabSwapAt) {
            UI.cancelCrossfade(container)
        } else {
            UI.crossfade(container, duration: UI.Transition.tab)
        }
    }

    private func showSelected(focus: Bool) {
        guard isViewLoaded else { return }
        revealGeneration += 1
        pendingReveal = nil
        let outgoing = container.subviews
        func removeOutgoing(keeping kept: NSView?) {
            for subview in outgoing where subview !== kept {
                subview.removeFromSuperview()
                subview.alphaValue = 1
            }
        }
        reloadStrip()
        scheduleHibernation()
        guard let browser = selectedBrowser else { removeOutgoing(keeping: nil); return }
        UI.pin(browser.view, to: container)
        if !browser.hasLoadedContents, outgoing.contains(where: { $0 !== browser.view }), view.window != nil {
            // A new or released tab has just built its view and its list is empty. Keep showing the previous view until the folder is read
            // (0.25 s at most), then switch in one go, so the empty list and navigation pane never flash.
            browser.view.alphaValue = 0
            let generation = revealGeneration
            pendingReveal = { [weak self, weak browser] in
                guard let browser else { return }
                if let self { self.fadeTabSwap() }
                browser.view.alphaValue = 1
                removeOutgoing(keeping: browser.view)
            }
            browser.whenContentsLoaded { [weak self] in self?.reveal(generation) }
            // Pass only Sendable things (a weak self and the generation number) to the timer.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                MainActor.assumeIsolated { self?.reveal(generation) }
            }
        } else {
            // Coming from another tab's view, crossfade briefly. Showing the same tab again changes nothing.
            if outgoing.contains(where: { $0 !== browser.view }) { fadeTabSwap() }
            browser.view.alphaValue = 1
            removeOutgoing(keeping: browser.view)
        }
        updateWindowTitle()
        guard focus, view.window != nil else { return }
        browser.restoreFocus()
    }

    // MARK: Releasing hidden tabs

    /// After this long, a hidden tab drops its view and list and keeps only its state. Coming back sooner shows it right away.
    /// For testing, shorten it with `-TabHibernationDelay seconds`.
    static var hibernationDelay: TimeInterval {
        let override = UserDefaults.standard.double(forKey: "TabHibernationDelay")
        return override > 0 ? override : 30
    }
    private var hibernationTimers: [ObjectIdentifier: Timer] = [:]

    /// Clears the schedule of the selected tab and schedules release for hidden tabs that have a view.
    private func scheduleHibernation() {
        guard !isClosed else { return }
        for browser in browsers {
            let id = ObjectIdentifier(browser)
            if browser === selectedBrowser {
                cancelHibernation(of: browser)
            } else if browser.isViewLoaded, hibernationTimers[id] == nil {
                hibernationTimers[id] = Timer.scheduledTimer(withTimeInterval: Self.hibernationDelay, repeats: false) {
                    [weak self, weak browser] _ in
                    MainActor.assumeIsolated {
                        guard let self, let browser else { return }
                        self.hibernationTimers[ObjectIdentifier(browser)] = nil
                        self.hibernate(browser)
                    }
                }
            }
        }
    }

    private func cancelHibernation(of browser: BrowserViewController) {
        hibernationTimers.removeValue(forKey: ObjectIdentifier(browser))?.invalidate()
    }

    /// Replaces a hidden tab with a new controller holding only its state. The tab strip name and icon stay; selecting it builds a new view
    /// restored to the same folder, history, sort, view, selection and scroll position. Tabs that cannot be released now (searching and so on) are checked again later.
    private func hibernate(_ browser: BrowserViewController) {
        guard !isClosed, let index = browsers.firstIndex(where: { $0 === browser }), index != selectedIndex else { return }
        guard browser.canHibernate else {
            scheduleHibernation()
            return
        }
        let replacement = BrowserViewController(restoring: browser.snapshot())
        browser.onChromeChange = nil
        browser.removeFromParent()
        browser.tearDown()
        attach(replacement)
        browsers[index] = replacement
        MemoryRelief.schedule()
    }

    /// Low memory notice: release every hidden tab without waiting.
    func hibernateHiddenTabs() {
        for browser in browsers where browser !== selectedBrowser && browser.isViewLoaded {
            cancelHibernation(of: browser)
            hibernate(browser)
        }
    }

    private func reloadStrip() {
        strip.tabs = browsers.map { TabStripView.Tab(title: $0.tabTitle, icon: $0.tabIcon, toolTip: $0.tabToolTip) }
        strip.selectedIndex = selectedIndex
    }

    private func browserChromeChanged(_ browser: BrowserViewController) {
        reloadStrip()
        if browser === selectedBrowser { updateWindowTitle() }
    }

    /// The window title is not visible, but the Window menu, Mission Control and accessibility use it.
    private func updateWindowTitle() {
        guard let browser = selectedBrowser, let window = view.window else { return }
        // AppKit lays out the title bar again on every change, so only set it when it differs.
        let represented = browser.isThisMac ? nil : browser.currentURL
        guard window.title != browser.windowTitle || window.representedURL != represented else { return }
        if window.title != browser.windowTitle { window.title = browser.windowTitle }
        if window.representedURL != represented { window.representedURL = represented }
        // Changing the title or represented file makes AppKit put the zoom button back without a notification. Leaving it until the next layout
        // draws it once and flickers, so move it again right away before drawing.
        onLayout?()
    }

    func setFullScreen(_ fullScreen: Bool) {
        strip.leadingInset = fullScreen ? 8 : TabStripView.trafficLightInset
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        updateWindowTitle()
        onLayout?()
    }

    // MARK: Menus (responder chain)

    /// Cmd+W "Close Tab". The title bar's close button goes straight to the window, so it closes the whole window.
    @objc func performClose(_ sender: Any?) {
        closeTab(at: selectedIndex)
    }

    @objc func selectNextTab(_ sender: Any?) {
        guard browsers.count > 1 else { return }
        select((selectedIndex + 1) % browsers.count)
    }

    @objc func selectPreviousTab(_ sender: Any?) {
        guard browsers.count > 1 else { return }
        select((selectedIndex + browsers.count - 1) % browsers.count)
    }

    /// Moves the current tab one place left or right. A way to reorder without the mouse (accessibility).
    @objc func moveTabLeft(_ sender: Any?) {
        moveTab(from: selectedIndex, to: selectedIndex - 1)
    }

    @objc func moveTabRight(_ sender: Any?) {
        moveTab(from: selectedIndex, to: selectedIndex + 1)
    }

    /// An Explorer window has a question sheet. The sheet is tied to the file operation queue waiting for an answer,
    /// so tabs don't move between windows meanwhile. Closing the sheet's window would leave no way to answer and stall the queue (RD-H1).
    private var hasPendingSheet: Bool {
        NSApp.windows.contains { $0.browserTabs != nil && $0.attachedSheet != nil }
    }

    @objc func moveTabToNewWindow(_ sender: Any?) {
        guard browsers.count > 1, !hasPendingSheet, let browser = selectedBrowser, let window = view.window else { return }
        detach(browser)
        let frame = window.frame.offsetBy(dx: 30, dy: -30)
        AppDelegate.shared.openWindow(with: [browser], frame: frame)
    }

    @objc func mergeAllWindows(_ sender: Any?) {
        guard let window = view.window, !hasPendingSheet else { return }
        let others = NSApp.orderedWindows.filter { $0 !== window && $0.browserTabs?.isClosed == false }
        for other in others {
            guard let tabs = other.browserTabs else { continue }
            for browser in tabs.browsers {
                tabs.detach(browser)
                attach(browser)
                browsers.append(browser)
            }
            other.close()
        }
        reloadStrip()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(selectNextTab(_:)), #selector(selectPreviousTab(_:)):
            return browsers.count > 1
        case #selector(moveTabLeft(_:)):
            return selectedIndex > 0
        case #selector(moveTabRight(_:)):
            return selectedIndex < browsers.count - 1
        case #selector(moveTabToNewWindow(_:)):
            return browsers.count > 1 && !hasPendingSheet
        case #selector(mergeAllWindows(_:)):
            return !hasPendingSheet && NSApp.windows.contains { $0 !== view.window && $0.isVisible && $0.browserTabs?.isClosed == false }
        default:
            return true
        }
    }
}

/// Background of the tab controller. Realigns the traffic lights after every layout.
@MainActor
private final class TabsRootView: NSView {
    var onLayout: (() -> Void)?
    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// Returns memory freed by closing tabs or windows to the system. malloc keeps freed pages around for reuse,
/// so Activity Monitor's memory figure (footprint) does not drop. Return it once, around when cleanup after closing ends.
/// The default malloc, though, mixes small blocks from several windows' objects on the same pages, so even with every window closed,
/// pages with a few live objects left cannot be returned (opening and closing 8 windows left 36 MB → 85 MB).
/// So Info.plist's LSEnvironment turns on MallocSpaceEfficient=1. In the same test it went back to 30 MB,
/// the peak fell from 154 MB to 108 MB, and CPU time stayed the same. It applies only when launched from Finder, the Dock or open.
@MainActor
enum MemoryRelief {
    private static var pending = false

    static func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            pending = false
            DispatchQueue.global(qos: .utility).async { _ = malloc_zone_pressure_relief(nil, 0) }
        }
    }
}
