import AppKit
import ExplorerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

    private var controllers: [BrowserWindowController] = []
    /// "Quit When Done" was chosen at Cmd+Q. Quit once the work finishes, even with windows open.
    private var quitWhenIdle = false { didSet { updateProgressQuitNotice() } }

    /// Also shows in the progress window that the app quits when the work finishes.
    private func updateProgressQuitNotice() {
        FileProgressCenter.shared.quitsWhenDone = quitWhenIdle
    }

    /// Browser of the current key window.
    static var keyBrowser: BrowserViewController? {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.activeBrowser
    }

    private var memoryPressureSource: DispatchSourceMemoryPressure?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Even with Explorer set as the default file viewer (NSFileViewer), Explorer's own "Show in Finder" must go to Finder.
        // Put Finder in the argument domain, visible only inside this app, to override the global setting. Nothing is written to disk.
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["NSFileViewer"] = "com.apple.finder"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tabs use our own tab strip. macOS window tabs are off.
        NSWindow.allowsAutomaticWindowTabbing = false
        // When system memory runs low, release the hidden tabs of every window at once.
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
        // Check runs don't steal focus from the app the user is working in.
        if DebugSnapshot.isRequested || DebugProgressHarness.isRequested {
            DebugSnapshot.runIfRequested()
            DebugProgressHarness.runIfRequested()
            return
        }
        #endif
        NSApp.activate()
        UpdateController.shared.checkInBackgroundIfDue()
    }

    /// Start folder from `open Explorer.app --args <folder>` or the executable's arguments. nil if missing or not a folder.
    private static func startFolder() -> URL? {
        var arguments = Array(CommandLine.arguments.dropFirst())
        // Skip NSUserDefaults arguments (-Key value).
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

    // MARK: Quitting (R1)

    /// Closing the last window does not quit; the app stays in the Dock. Clicking the Dock icon later only opens a window
    /// instead of relaunching, so it is fast. File operations also finish without a window. Quit only with Cmd+Q or "Quit" in the Dock menu.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppState.shared.operations.isBusy else { return .terminateNow }
        if quitWhenIdle { return .terminateCancel }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("File operations are in progress.")
        alert.informativeText = L("Quitting now will interrupt these operations. Would you like to quit when they’re done?")
        alert.addButton(withTitle: L("Quit When Done"))
        alert.addButton(withTitle: L("Cancel"))
        alert.buttons[1].keyEquivalent = "\u{1b}"
        // If the queue emptied while the question was up, quit now.
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        guard AppState.shared.operations.isBusy else { return .terminateNow }
        // Waiting with terminateLater stops AppKit from running MainActor work, so the queue would never finish.
        // So cancel for now and quit again once the queue empties.
        quitWhenIdle = true
        // Show the progress window right away so it is clear what we are waiting for.
        FileProgressCenter.shared.showNow()
        return .terminateCancel
    }

    /// Quitting is final only after the queue empties, so deleting backups here never overlaps running work.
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

    /// The Dock icon was clicked. With no Explorer window, open a new one at the home folder.
    /// With only minimized windows, leave it to AppKit's default (restoring the window).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, controllers.isEmpty {
            openWindow(at: Location.home)
            return false
        }
        return true
    }

    /// Dock icon menu. Like Finder, "New Window" opens another window (the system adds the window list and Quit).
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let item = NSMenuItem(title: L("New Window"), action: #selector(newWindow(_:)), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    /// A folder or file was dropped on the Dock icon or opened with `open -a`. With Explorer set as the default file viewer
    /// (NSFileViewer), other apps' "Show in Finder" arrives the same way. The two cannot be told apart, so a folder opens that folder
    /// and a file opens its enclosing folder with the file selected. Files in the same folder are selected together in one tab.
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

    // MARK: Windows and tabs (N8, N9)

    @discardableResult
    func openWindow(at url: URL) -> BrowserWindowController {
        openWindow(with: [BrowserViewController(url: url)])
    }

    /// Opens a new window with a tab torn off another window.
    @discardableResult
    func openWindow(with browsers: [BrowserViewController], frame: NSRect? = nil) -> BrowserWindowController {
        let controller = BrowserWindowController(browsers: browsers, frame: frame)
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            self.controllers.removeAll { $0 === controller }
            // Once the last window closes, there is no need to hold the icon cache while the app sits in the Dock.
            if self.controllers.isEmpty { IconCache.shared.invalidate() }
        }
        controllers.append(controller)
        controller.showWindow(nil)
        return controller
    }

    /// Opens and selects a new tab right after the window's current tab. Opens a new window if it is not an Explorer window.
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

    /// Window menu. Shows the closed progress window again.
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
