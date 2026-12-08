import AppKit

/// 탐색기 창 하나. 탭(N8)은 macOS 창 탭이 아니라 자체 탭 줄(TabStripView)과 탭별 BrowserViewController 로 만든다.
/// 제목 표시줄은 투명하게 하고 그 자리에 탭 줄을 둔다. 신호등 버튼은 탭 줄 가운데 높이로 옮긴다.
@MainActor
final class BrowserWindowController: NSWindowController, NSWindowDelegate {
    let tabs: BrowserTabsController
    var onClose: (() -> Void)?

    convenience init(url: URL) {
        self.init(browsers: [BrowserViewController(url: url)])
    }

    /// 다른 창에서 떼어 온 탭으로 새 창을 만들 때도 쓴다.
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
        // AppKit 이 제목 표시줄을 다시 배치하면(창 표시, 제목·대표 파일 변경, 외형 변경 등) 신호등이 제자리로
        // 돌아간다. 다음 차례에 옮기면 제자리 모습이 한 번 그려져 깜박이므로, 틀이 바뀌는 그 자리에서 바로 옮긴다.
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        let container = buttons.first?.superview?.superview
        for view in buttons + [container].compactMap({ $0 }) {
            view.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(titlebarFrameChanged(_:)),
                                                   name: NSView.frameDidChangeNotification, object: view)
        }
    }

    private var isPositioningTrafficLights = false
    /// 옮기는 도중에 AppKit 이 버튼을 또 옮겼다. 한 번 더 맞춘다.
    private var trafficLightsMovedDuringPass = false
    private var trafficLightsCheckScheduled = false

    @objc private func titlebarFrameChanged(_ note: Notification) {
        // 옮기는 도중의 알림을 버리면 그사이 AppKit 이 옮긴 버튼(예: 확대 버튼)이 제자리에 남는다.
        guard !isPositioningTrafficLights else { trafficLightsMovedDuringPass = true; return }
        positionTrafficLights()
        // AppKit 이 알림 뒤에 같은 배치 안에서 또 옮기는 경우를 위해 다음 차례에 한 번 더 확인한다.
        guard !trafficLightsCheckScheduled else { return }
        trafficLightsCheckScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.trafficLightsCheckScheduled = false
            self?.positionTrafficLights()
        }
    }

    override func showWindow(_ sender: Any?) {
        // 첫 탭은 창에 붙기 전에 보여져 포커스를 두지 못했다. 그대로 띄우면 AppKit 이 키 뷰 순서의 첫 칸인
        // 검색 상자에 포커스를 주고, 검색 상자가 넓어졌다가 파일 목록으로 포커스가 옮겨 갈 때 다시 줄어든다.
        if let window, window.firstResponder === window { tabs.selectedBrowser?.restoreFocus() }
        super.showWindow(sender)
        positionTrafficLights()
        DispatchQueue.main.async { [weak self] in self?.positionTrafficLights() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func windowWillClose(_ notification: Notification) {
        tabs.tearDownAll()
        onClose?()
        // AppKit 은 닫힌 창 객체를 한동안 놓지 않는다 (NSApp 의 이전 키 창 등). 창이 탭 컨트롤러와
        // 모든 탭의 화면을 계속 쥐고 있지 않도록 닫힌 뒤 내용을 떼어 낸다. 남는 것은 빈 창 껍데기뿐이다.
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

    /// 신호등 버튼을 탭 줄 가운데 높이로 내린다. AppKit 이 제목 표시줄을 다시 배치하면 되돌아가므로
    /// 크기가 바뀔 때마다 다시 부른다.
    func positionTrafficLights() {
        guard let window, !window.styleMask.contains(.fullScreen), !isPositioningTrafficLights,
              let close = window.standardWindowButton(.closeButton),
              let titlebar = close.superview, let container = titlebar.superview else { return }
        // 여기서 바꾸는 틀도 알림을 보낸다. 그 알림으로 다시 들어오지 않게 막되, 도중에 버튼이 또 움직였으면
        // 모두 제자리에 설 때까지 (몇 번 안에) 다시 맞춘다.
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

/// 제목 표시줄 없이도 키 창이 될 수 있는 탐색기 창.
@MainActor
final class BrowserWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

extension NSWindow {
    /// 탐색기 창이면 탭 관리자.
    @MainActor var browserTabs: BrowserTabsController? { contentViewController as? BrowserTabsController }
    /// 탐색기 창의 활성 탭.
    @MainActor var activeBrowser: BrowserViewController? { browserTabs?.selectedBrowser }
}

/// 창 하나의 탭 묶음. 탭마다 BrowserViewController 하나를 두어 기록(N1)과 상태가 탭별로 따로다.
/// 활성 탭의 화면만 창에 붙이고 나머지는 떼어 둔다.
/// "탭 닫기"(Cmd+W)와 탭 전환 메뉴는 응답자 체인에서 창보다 먼저 이 컨트롤러가 받는다.
@MainActor
final class BrowserTabsController: NSViewController, NSMenuItemValidation {
    private(set) var browsers: [BrowserViewController] = []
    private(set) var selectedIndex = 0
    private let strip = TabStripView()
    private let stripBackground = MicaView(tintAlpha: 0.88, color: Theme.tabStripBackground)
    private let container = NSView()
    /// 창이 닫혀 모든 탭을 정리했다. 닫힌 창에 질문을 띄우지 않는 데 쓴다 (R3).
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

    // MARK: 탭 추가·제거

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

    /// 탭을 정리하지 않고 떼어 낸다. 다른 창으로 옮길 때 쓴다.
    func detach(_ browser: BrowserViewController) {
        guard let index = browsers.firstIndex(where: { $0 === browser }) else { return }
        let wasSelected = index == selectedIndex
        cancelHibernation(of: browser)
        // 풀어 놓은 탭은 화면이 없다. view 를 부르면 화면을 새로 만든다.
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

    /// 탭 하나를 닫는다. 그 탭의 감시·검색은 멈추고, 이미 시작한 파일 작업은 끝까지 한다 (R1).
    /// 마지막 탭이면 창을 닫는다.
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

    // MARK: 선택

    func select(_ index: Int) {
        guard browsers.indices.contains(index) else { return }
        if index == selectedIndex, selectedBrowser?.view.superview === container {
            reloadStrip()
            return
        }
        // 떠나는 탭의 입력 포커스를 기억해 두었다가 돌아오면 되살린다.
        selectedBrowser?.saveFocus()
        selectedIndex = index
        showSelected(focus: true)
    }

    /// 기다리던 새 탭 보이기를 취소할 때 올린다.
    private var revealGeneration = 0
    /// 새 탭을 보이고 이전 화면을 떼는 일. 폴더를 다 읽거나 0.25초가 지나면 먼저 오는 쪽이 한 번 한다.
    private var pendingReveal: (() -> Void)?

    private func reveal(_ generation: Int) {
        guard generation == revealGeneration, let action = pendingReveal else { return }
        revealGeneration += 1
        pendingReveal = nil
        action()
    }

    /// 직전에 탭을 바꾼 시각. ⌃Tab 을 누르고 있는 것처럼 연달아 바꾸면 섞지 않고 바로 바꾼다.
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
            // 새 탭이나 풀어 놓았던 탭은 화면을 방금 만들어 목록이 비어 있다. 폴더를 다 읽을 때까지
            // (길어도 0.25초) 이전 화면을 보여 주고 한 번에 바꾼다. 빈 목록과 탐색 창이 깜박이지 않는다.
            browser.view.alphaValue = 0
            let generation = revealGeneration
            pendingReveal = { [weak self, weak browser] in
                guard let browser else { return }
                if let self { self.fadeTabSwap() }
                browser.view.alphaValue = 1
                removeOutgoing(keeping: browser.view)
            }
            browser.whenContentsLoaded { [weak self] in self?.reveal(generation) }
            // 타이머에는 Sendable 한 것(약한 self 와 세대 번호)만 넘긴다.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                MainActor.assumeIsolated { self?.reveal(generation) }
            }
        } else {
            // 다른 탭 화면에서 넘어오면 짧게 섞어 바꾼다. 같은 탭을 다시 보일 때는 그대로 둔다.
            if outgoing.contains(where: { $0 !== browser.view }) { fadeTabSwap() }
            browser.view.alphaValue = 1
            removeOutgoing(keeping: browser.view)
        }
        updateWindowTitle()
        guard focus, view.window != nil else { return }
        browser.restoreFocus()
    }

    // MARK: 숨은 탭 풀어 놓기

    /// 숨은 탭은 이만큼 지나면 화면과 목록을 버리고 상태만 남긴다. 그 안에 돌아오면 바로 보인다.
    /// 시험할 때는 `-TabHibernationDelay 초` 로 줄일 수 있다.
    static var hibernationDelay: TimeInterval {
        let override = UserDefaults.standard.double(forKey: "TabHibernationDelay")
        return override > 0 ? override : 30
    }
    private var hibernationTimers: [ObjectIdentifier: Timer] = [:]

    /// 고른 탭의 예약은 지우고, 숨은 탭 중 화면이 있는 것은 풀어 놓기를 예약한다.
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

    /// 숨은 탭을 상태만 든 새 컨트롤러로 바꾼다. 탭 줄의 이름·아이콘은 그대로이고, 고르면 화면을 새로 만들어
    /// 같은 폴더·기록·정렬·보기·선택·스크롤 위치로 되살린다. 지금 할 수 없는 탭(검색 중 등)은 나중에 다시 본다.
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

    /// 메모리가 부족하다는 알림: 기다리지 않고 숨은 탭을 모두 풀어 놓는다.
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

    /// 창 제목은 보이지 않지만 윈도우 메뉴, Mission Control, 손쉬운 사용에 쓰인다.
    private func updateWindowTitle() {
        guard let browser = selectedBrowser, let window = view.window else { return }
        // 바꿀 때마다 AppKit 이 제목 표시줄을 다시 배치하므로 달라졌을 때만 넣는다.
        let represented = browser.isThisMac ? nil : browser.currentURL
        guard window.title != browser.windowTitle || window.representedURL != represented else { return }
        if window.title != browser.windowTitle { window.title = browser.windowTitle }
        if window.representedURL != represented { window.representedURL = represented }
        // 제목이나 대표 파일을 바꾸면 AppKit 이 확대 버튼을 알림 없이 제자리로 되돌린다. 다음 배치까지 두면
        // 그 모습이 한 번 그려져 깜박이므로 그리기 전에 바로 다시 옮긴다.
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

    // MARK: 메뉴 (응답자 체인)

    /// Cmd+W "탭 닫기". 제목 표시줄의 닫기 버튼은 창에 바로 보내므로 창 전체를 닫는다.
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

    /// 지금 탭을 한 칸 왼쪽·오른쪽으로 옮긴다. 마우스 없이 순서를 바꾸는 길이다 (손쉬운 사용).
    @objc func moveTabLeft(_ sender: Any?) {
        moveTab(from: selectedIndex, to: selectedIndex - 1)
    }

    @objc func moveTabRight(_ sender: Any?) {
        moveTab(from: selectedIndex, to: selectedIndex + 1)
    }

    /// 질문 시트가 붙은 탐색기 창이 있다. 시트는 응답을 기다리는 파일 작업 큐와 이어져 있으므로
    /// 그동안 탭을 창 사이로 옮기지 않는다. 시트의 창을 닫으면 응답할 길이 없어 큐가 멈춘다 (RD-H1).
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

/// 탭 컨트롤러의 바탕. 배치가 끝날 때마다 신호등 버튼 위치를 다시 맞춘다.
@MainActor
private final class TabsRootView: NSView {
    var onLayout: (() -> Void)?
    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// 탭이나 창을 닫아 해제한 메모리를 시스템에 돌려준다. malloc 은 해제한 페이지를 다시 쓰려고 붙잡아 두어
/// 활동 모니터의 메모리 값(footprint)이 줄지 않는다. 닫힌 뒤 정리가 끝날 즈음 한 번만 돌려준다.
/// 다만 기본 malloc 은 작은 블록을 여러 창의 객체와 같은 페이지에 섞어 두어, 창을 모두 닫아도 살아 있는
/// 객체가 조금씩 남은 페이지는 돌려주지 못한다 (창 8개를 열고 닫으면 36MB → 85MB 로 남았다).
/// 그래서 Info.plist 의 LSEnvironment 로 MallocSpaceEfficient=1 을 켠다. 같은 시험에서 30MB 로 돌아오고
/// 최고치도 154MB → 108MB 로 줄며 CPU 시간은 같았다. Finder·Dock·open 으로 띄울 때만 적용된다.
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
