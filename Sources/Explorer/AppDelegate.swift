import AppKit
import ExplorerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

    private var controllers: [BrowserWindowController] = []
    /// Cmd+Q 에서 "끝난 뒤 종료"를 골랐다. 작업이 끝나면 창이 있어도 종료한다.
    private var quitWhenIdle = false { didSet { updateProgressQuitNotice() } }

    /// 작업이 끝나면 종료한다는 것을 진행률 창에도 보인다.
    private func updateProgressQuitNotice() {
        FileProgressCenter.shared.quitsWhenDone = quitWhenIdle
    }

    /// 현재 키 창의 탐색 화면.
    static var keyBrowser: BrowserViewController? {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.activeBrowser
    }

    private var memoryPressureSource: DispatchSourceMemoryPressure?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Explorer 를 기본 파일 뷰어(NSFileViewer)로 정해도 Explorer 의 "Finder 에서 보기"는 Finder 로 가야 한다.
        // 이 앱 안에서만 보이는 인자 도메인에 Finder 를 넣어 전역 설정을 덮는다. 디스크에는 쓰지 않는다.
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["NSFileViewer"] = "com.apple.finder"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 탭은 자체 탭 줄로 만든다. macOS 창 탭은 끈다.
        NSWindow.allowsAutomaticWindowTabbing = false
        // 시스템 메모리가 부족해지면 모든 창의 숨은 탭을 바로 풀어 놓는다.
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler {
            MainActor.assumeIsolated {
                for window in NSApp.windows { window.browserTabs?.hibernateHiddenTabs() }
            }
        }
        pressure.resume()
        memoryPressureSource = pressure
        AppState.shared.applyTheme()
        NSApp.mainMenu = MainMenu.build()
        GlobalKeyHandler.install()
        AppState.shared.operations.onIdle = { [weak self] in self?.operationsDidFinish() }
        AppState.cleanupStaleArtifactsInBackground()
        if controllers.isEmpty { openWindow(at: Self.startFolder() ?? Location.home) }
        #if DEBUG
        // 확인용 실행은 사용자가 쓰는 앱에서 초점을 빼앗지 않는다.
        if DebugSnapshot.isRequested || DebugProgressHarness.isRequested {
            DebugSnapshot.runIfRequested()
            DebugProgressHarness.runIfRequested()
            return
        }
        #endif
        NSApp.activate()
        UpdateController.shared.checkInBackgroundIfDue()
    }

    /// `open Explorer.app --args <폴더>` 또는 실행 파일 인자로 받은 시작 폴더. 없거나 폴더가 아니면 nil.
    private static func startFolder() -> URL? {
        var arguments = Array(CommandLine.arguments.dropFirst())
        // NSUserDefaults 인자(-Key value)는 건너뛴다.
        var paths: [String] = []
        while let argument = arguments.first {
            arguments.removeFirst()
            if argument.hasPrefix("-") {
                if !arguments.isEmpty { arguments.removeFirst() }
                continue
            }
            paths.append(argument)
        }
        for path in paths {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                return url
            }
        }
        return nil
    }

    // MARK: 종료 (R1)

    /// 마지막 창을 닫아도 종료하지 않고 Dock 에 남는다. 다음에 Dock 아이콘을 누르면 다시 띄우지 않고
    /// 창만 열므로 빠르다. 파일 작업도 창 없이 끝까지 한다. 종료는 Cmd+Q 나 Dock 메뉴의 "종료"로만 한다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppState.shared.operations.isBusy else { return .terminateNow }
        if quitWhenIdle { return .terminateCancel }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("파일 작업이 진행 중입니다.")
        alert.informativeText = L("지금 종료하면 작업이 중간에 끊깁니다. 작업이 끝난 뒤 종료할까요?")
        alert.addButton(withTitle: L("끝난 뒤 종료"))
        alert.addButton(withTitle: L("취소"))
        alert.buttons[1].keyEquivalent = "\u{1b}"
        // 큐가 질문 사이에 비었으면 바로 종료한다.
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        guard AppState.shared.operations.isBusy else { return .terminateNow }
        // terminateLater 로 기다리면 AppKit 이 MainActor 작업을 돌리지 않아 큐가 끝나지 않는다.
        // 그래서 지금은 취소하고, 큐가 비면 다시 종료한다.
        quitWhenIdle = true
        // 무엇을 기다리는지 보이도록 진행률 창을 바로 띄운다.
        FileProgressCenter.shared.showNow()
        return .terminateCancel
    }

    /// 큐가 빈 뒤에만 종료가 확정되므로 여기서 백업을 지워도 실행 중인 작업과 겹치지 않는다.
    func applicationWillTerminate(_ notification: Notification) {
        guard !AppState.shared.operations.isBusy else { return }
        AppState.shared.discardAllBackups()
    }

    private func operationsDidFinish() {
        let quit = quitWhenIdle
        quitWhenIdle = false
        if quit { NSApp.terminate(nil); return }
        UpdateController.shared.showPendingIfAny()
    }

    /// Dock 아이콘을 눌렀다. 탐색기 창이 하나도 없으면 홈 폴더로 새 창을 연다.
    /// 최소화된 창만 있으면 AppKit 기본 동작(창 되살리기)에 맡긴다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, controllers.isEmpty {
            openWindow(at: Location.home)
            return false
        }
        return true
    }

    /// Dock 아이콘 우클릭 메뉴. Finder 처럼 "새 창" 으로 창을 하나 더 연다 (열린 창 목록과 종료는 시스템이 붙인다).
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: L("새 창"), action: #selector(newWindow(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    /// Dock 아이콘에 폴더나 파일을 끌어다 놓거나 `open -a` 로 연 경우. Explorer 를 기본 파일 뷰어(NSFileViewer)로
    /// 정해 두면 다른 앱의 "Finder 에서 보기"도 같은 요청으로 온다. 두 요청은 구별되지 않으므로 폴더는 그 폴더를 열고,
    /// 파일은 들어 있는 폴더를 열어 그 파일을 고른다. 같은 폴더의 파일들은 한 탭에서 함께 고른다.
    func application(_ application: NSApplication, open urls: [URL]) {
        var folders: [URL] = []
        var selections: [URL: [URL]] = [:]
        for url in urls {
            let isFolder = (try? FileItem.load(url))?.isNavigable == true
            let folder = (isFolder ? url : url.deletingLastPathComponent()).standardizedFileURL
            if selections[folder] == nil { folders.append(folder); selections[folder] = [] }
            if !isFolder { selections[folder]?.append(url) }
        }
        for folder in folders {
            let browser = BrowserViewController(url: folder, selecting: selections[folder] ?? [])
            if let window = NSApp.keyWindow, let tabs = window.browserTabs, !tabs.isClosed {
                tabs.addTab(browser, after: tabs.selectedIndex)
                window.makeKeyAndOrderFront(nil)
            } else {
                openWindow(with: [browser])
            }
        }
        NSApp.activate()
    }

    // MARK: 창과 탭 (N8, N9)

    @discardableResult
    func openWindow(at url: URL) -> BrowserWindowController {
        openWindow(with: [BrowserViewController(url: url)])
    }

    /// 다른 창에서 떼어 온 탭으로 새 창을 연다.
    @discardableResult
    func openWindow(with browsers: [BrowserViewController], frame: NSRect? = nil) -> BrowserWindowController {
        let controller = BrowserWindowController(browsers: browsers, frame: frame)
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            self.controllers.removeAll { $0 === controller }
            // 마지막 창을 닫으면 Dock 에 남아 있는 동안 아이콘 캐시도 들고 있을 필요가 없다.
            if self.controllers.isEmpty { IconCache.shared.invalidate() }
        }
        controllers.append(controller)
        controller.showWindow(nil)
        return controller
    }

    /// 창의 현재 탭 바로 뒤에 새 탭을 열고 고른다. 탐색기 창이 아니면 새 창을 연다.
    func openTab(in window: NSWindow?, at url: URL) {
        guard let window, let tabs = window.browserTabs, !tabs.isClosed else {
            openWindow(at: url)
            return
        }
        tabs.addTab(BrowserViewController(url: url), after: tabs.selectedIndex)
        window.makeKeyAndOrderFront(nil)
    }

    private var currentFolder: URL {
        Self.keyBrowser?.currentURL ?? Location.home
    }

    @objc func newWindow(_ sender: Any?) {
        openWindow(at: currentFolder)
    }

    @objc func setTheme(_ sender: NSMenuItem) {
        if let theme = AppState.ThemeMode(rawValue: sender.tag) { AppState.shared.theme = theme }
    }

    /// 창 메뉴. 닫았던 진행률 창을 다시 띄운다.
    @objc func showFileProgress(_ sender: Any?) {
        FileProgressCenter.shared.showNow()
    }

    @objc func newTab(_ sender: Any?) {
        if let window = NSApp.keyWindow, window.browserTabs != nil {
            openTab(in: window, at: currentFolder)
        } else {
            openWindow(at: currentFolder)
        }
    }
}

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(setTheme(_:)) {
            menuItem.state = menuItem.tag == AppState.shared.theme.rawValue ? .on : .off
        }
        if menuItem.action == #selector(showFileProgress(_:)) {
            return FileProgressCenter.shared.hasJobs
        }
        return true
    }
}
