import AppKit
import ExplorerCore

/// V3 view modes. Values match Cmd+1 to 4.
enum ViewMode: Int, CaseIterable {
    case details = 1, list, mediumIcons, largeIcons

    var title: String {
        switch self {
        case .details: return L("Details")
        case .list: return L("List")
        case .mediumIcons: return L("Medium icons")
        case .largeIcons: return L("Large icons")
        }
    }
}

/// The view of one tab: address bar, command bar, navigation pane, file list, preview pane and status bar.
@MainActor
final class BrowserViewController: NSViewController {
    let state = AppState.shared
    private(set) var history: NavigationHistory
    var currentURL: URL { history.current }
    var isThisMac: Bool { Location.isThisMac(currentURL) }
    var isSearching: Bool { searchQuery != nil }

    var sortOrder = ExplorerCore.SortOrder()
    private(set) var viewMode: ViewMode = .details
    private(set) var previewVisible = false
    private var rawItems: [FileItem] = []
    private var searchQuery: String?
    private var search: FileSearch?
    private var watcher: DirectoryWatcher?
    private var loadGeneration = 0
    private let cloudLoader = CloudStatusLoader()
    private var cloudPollTimer: Timer?
    /// Items asked to "Download Now" and when. A folder's own status does not change until everything is downloaded,
    /// so it shows as syncing and keeps being reread until done (up to 30 minutes).
    private var requestedDownloads: [URL: Date] = [:]
    /// Online-only files that open once downloaded. Opening one again meanwhile does nothing; "Free Up Space" drops it.
    private var pendingOpens: Set<URL> = []
    /// Folder whose contents the list shows (Location.key). Differs from the current location while showing search results or another folder.
    private var listedLocation: String?
    /// Search results not yet on screen. Collected a few batches at a time and sorted in the background (M8).
    private var pendingResults: [FileItem] = []
    /// Search generation the 0.3 s batch timer and background sort belong to. Generations keep an old one from blocking a new search (R2).
    private var searchFlushGeneration: Int?
    private var searchSortGeneration: Int?
    private var didLayoutSplit = false
    /// Default navigation pane width. Narrow, like the Finder sidebar.
    static let defaultNavWidth: CGFloat = 200

    // View elements. All lazy: a released tab (a controller whose view is not built yet) must not create them, to stay light.
    private lazy var backButton = UI.circleButton("arrow.left", tip: L("Back (⌘[)"), target: self, action: #selector(goBack(_:)))
    private lazy var forwardButton = UI.circleButton("arrow.right", tip: L("Forward (⌘])"), target: self, action: #selector(goForward(_:)))
    private lazy var upButton = UI.circleButton("arrow.up", tip: L("Up (⌥↑)"), target: self, action: #selector(goUp(_:)))
    private lazy var refreshButton = UI.circleButton("arrow.clockwise", tip: L("Refresh (F5)"), target: self, action: #selector(refresh(_:)))
    private(set) lazy var addressBar = AddressBar()
    private(set) lazy var searchField = ThemedSearchField()
    private lazy var searchBox = SearchBox(field: searchField)
    private(set) lazy var commandBar = CommandBar(browser: self)
    private(set) lazy var navPane = NavigationPane()
    private(set) lazy var fileList = FileListController()
    private(set) lazy var thisMacView = ThisMacView()
    private(set) lazy var previewPane = PreviewPane()
    /// Files shown in Quick Look while this tab controls the panel.
    var quickLookURLs: [URL] = []
    /// Online-only file the panel is downloading to show it.
    private(set) var quickLookDownload: URL?
    private(set) lazy var statusBar = StatusBar()
    private lazy var splitView = ThemedSplitView()
    private lazy var centerContainer = FillView(Theme.contentBackground)

    /// The tab name, icon or window title changed. The tab manager redraws the tab strip.
    var onChromeChange: ((BrowserViewController) -> Void)?
    /// Input focus when switching to another tab. Restored on return to this tab.
    weak var savedFirstResponder: NSView?
    /// Text being edited in the address bar when switching to another tab. Editing resumes on return (RD-L1).
    private var savedAddressDraft: AddressBar.Draft?
    private(set) var tabTitle = ""
    private(set) var tabIcon = NSImage()
    private(set) var tabToolTip = ""
    private(set) var windowTitle = ""

    /// Items to select in the first list read. Used when another app's "Show in Finder" sends a file.
    private var initialSelection: [URL]
    /// Scrolls the list so the first selected item is visible.
    private var revealsSelection = false

    init(url: URL, selecting: [URL] = []) {
        history = NavigationHistory(start: Location.isThisMac(url) ? url : url.standardizedFileURL)
        initialSelection = selecting.map(\.standardizedFileURL)
        super.init(nibName: nil, bundle: nil)
    }

    // MARK: Releasing hidden tabs

    /// State for restoring a tab that was released after staying hidden for long. The view is rebuilt when it is selected.
    struct Snapshot {
        let history: NavigationHistory
        let sortOrder: ExplorerCore.SortOrder
        let viewMode: ViewMode
        let previewVisible: Bool
        let navWidth: CGFloat
        let selection: [URL]
        let scrollOrigin: NSPoint
        let tabTitle: String
        let tabIcon: NSImage
        let tabToolTip: String
        let windowTitle: String
    }

    /// Released tab state. Restored when the view is first built.
    private var restoring: Snapshot?
    /// Scroll position to restore in the reread list.
    private var pendingScrollOrigin: NSPoint?

    convenience init(restoring snapshot: Snapshot) {
        self.init(url: snapshot.history.current)
        history = snapshot.history
        sortOrder = snapshot.sortOrder
        tabTitle = snapshot.tabTitle
        tabIcon = snapshot.tabIcon
        tabToolTip = snapshot.tabToolTip
        windowTitle = snapshot.windowTitle
        restoring = snapshot
    }

    /// Whether dropping the view loses nothing. Search results, an address or name being edited, and download tracking cannot be restored, so those tabs stay.
    var canHibernate: Bool {
        isViewLoaded && !isClosed && view.window == nil && !isSearching && savedAddressDraft == nil
            && requestedDownloads.isEmpty && !fileList.isRenaming
    }

    func snapshot() -> Snapshot {
        Snapshot(history: history, sortOrder: sortOrder, viewMode: viewMode, previewVisible: previewVisible,
                 navWidth: navPane.frame.width, selection: fileList.selectedURLs, scrollOrigin: fileList.scrollOrigin,
                 tabTitle: tabTitle, tabIcon: tabIcon, tabToolTip: tabToolTip, windowTitle: windowTitle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Building the view

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1180, height: 720))
        buildLayout()
    }

    private func buildLayout() {
        let navButtons = NSStackView(views: [backButton, forwardButton, upButton, refreshButton])
        navButtons.spacing = Theme.Space.xs

        searchField.placeholderString = L("Search")
        searchField.sendsSearchStringImmediately = false
        searchField.target = self
        searchField.action = #selector(searchFieldChanged(_:))
        searchField.setAccessibilityLabel(L("Search box"))

        // Address row: ← → ↑ ⟳ round buttons, a rounded address field and a rounded search field on the right (DESIGN §1).
        let top = FillView(Theme.toolbarBackground)
        let topStack = NSStackView(views: [navButtons, addressBar, searchBox])
        topStack.orientation = .horizontal
        topStack.spacing = Theme.Space.s
        topStack.edgeInsets = NSEdgeInsets(top: 0, left: Theme.Space.m, bottom: 0, right: Theme.Space.m)
        UI.pin(topStack, to: top)
        addressBar.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchBox.installWidth(relativeTo: top)

        splitView.isVertical = true
        splitView.dividerStyle = .thin
        // Renamed when the default navigation pane width shrank, so an old saved width does not open it wide.
        splitView.autosaveName = "ExplorerSplit2"
        splitView.addArrangedSubview(navPane)
        splitView.addArrangedSubview(centerContainer)
        splitView.addArrangedSubview(previewPane)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(260), forSubviewAt: 0)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(240), forSubviewAt: 1)
        splitView.setHoldingPriority(NSLayoutConstraint.Priority(255), forSubviewAt: 2)
        navPane.widthAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        centerContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
        previewPane.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        previewPane.isHidden = true

        UI.pin(fileList.containerView, to: centerContainer)
        UI.pin(thisMacView, to: centerContainer)
        thisMacView.isHidden = true

        var previousBottom = view.topAnchor
        for subview in [top, commandBar, splitView, statusBar] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
            NSLayoutConstraint.activate([
                subview.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                subview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                subview.topAnchor.constraint(equalTo: previousBottom),
            ])
            previousBottom = subview.bottomAnchor
        }
        NSLayoutConstraint.activate([
            top.heightAnchor.constraint(equalToConstant: Theme.Metric.addressRowHeight),
            commandBar.heightAnchor.constraint(equalToConstant: Theme.Metric.commandBarHeight),
            statusBar.heightAnchor.constraint(equalToConstant: Theme.Metric.statusBarHeight),
            statusBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        fileList.delegate = self
        fileList.showExtensions = state.showExtensions
        fileList.updateSortIndicator(sortOrder)

        addressBar.onNavigate = { [weak self] url in self?.navigate(to: url) }
        addressBar.onSubmit = { [weak self] text in self?.submitAddress(text) }
        addressBar.onEditingEnded = { [weak self] in self?.fileList.focus() }

        navPane.onNavigate = { [weak self] url in self?.navigate(to: url) }
        navPane.onOpenInNewTab = { [weak self] url in self?.openTab(at: url) }
        navPane.onDrop = { [weak self] urls, folder, operation in
            self?.transfer(urls, to: folder, move: operation == .move)
            return self != nil
        }
        navPane.onProperties = { url in PropertiesWindowController.show(for: [url]) }
        navPane.onTrash = { [weak self] urls in self?.trash(urls) }
        navPane.reloadAll()

        thisMacView.onOpen = { [weak self] url in self?.navigate(to: url) }
        statusBar.onModeChange = { [weak self] mode in self?.setViewMode(mode) }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(settingsDidChange(_:)), name: AppState.settingsChanged, object: nil)
        center.addObserver(self, selector: #selector(clipboardDidChange(_:)), name: AppState.clipboardChanged, object: nil)
        center.addObserver(self, selector: #selector(pinsDidChange(_:)), name: AppState.pinsChanged, object: nil)
        center.addObserver(self, selector: #selector(volumesDidChange(_:)), name: AppState.volumesChanged, object: nil)
        center.addObserver(self, selector: #selector(networkLocationsDidChange(_:)), name: NetworkLocations.changed, object: nil)
        center.addObserver(self, selector: #selector(filesDidChange(_:)), name: AppState.filesChanged, object: nil)

        if let restoring {
            setViewMode(restoring.viewMode)
            pendingScrollOrigin = restoring.scrollOrigin
            didChangeLocation(selecting: restoring.selection)
        } else {
            revealsSelection = !initialSelection.isEmpty
            didChangeLocation(selecting: initialSelection)
            initialSelection = []
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if !didLayoutSplit {
            didLayoutSplit = true
            // A released tab has just built its view and is not laid out yet. Lay it out before setting widths.
            (view.superview ?? view).layoutSubtreeIfNeeded()
            // Restore a released tab to its original width, not the narrow width it got laid out at outside the window.
            if let width = restoring?.navWidth, width >= 150 {
                splitView.setPosition(width, ofDividerAt: 0)
            } else if navPane.frame.width < 150 {
                splitView.setPosition(Self.defaultNavWidth, ofDividerAt: 0)
            }
            fileList.focus()
            // Open the preview pane after the split view widths are set.
            if restoring?.previewVisible == true { setPreviewVisible(true) }
            restoring = nil
        }
        updateChrome()
    }

    /// Whether the first folder has been read. Until then a new tab keeps the previous tab's view, so an empty list never flashes.
    private(set) var hasLoadedContents = false
    private var contentsWaiters: [() -> Void] = []

    /// Called once the first folder is read (right away if it already is).
    func whenContentsLoaded(_ action: @escaping () -> Void) {
        if hasLoadedContents { action() } else { contentsWaiters.append(action) }
    }

    private func contentsDidLoad() {
        guard !hasLoadedContents else { return }
        hasLoadedContents = true
        let waiters = contentsWaiters
        contentsWaiters = []
        waiters.forEach { $0() }
    }

    /// The window closed and tearDown finished. Used to avoid asking questions in a closed window (R3).
    private(set) var isClosed = false

    /// Stops background work and watching when the window closes.
    func tearDown() {
        isClosed = true
        contentsWaiters = []
        // A tab without a view (a released tab) has nothing to clean up. Touching view elements here would build them.
        guard isViewLoaded else { return }
        if let deniedObserver { NotificationCenter.default.removeObserver(deniedObserver) }
        deniedObserver = nil
        search?.cancel()
        search = nil
        watcher?.stop()
        watcher = nil
        loadGeneration += 1
        stopCloudStatus(clear: false)
        previewPane.show(nil)
        NotificationCenter.default.removeObserver(self)
        // Release the closed tab's item list now. AppKit holds closed windows for a while (NSApp's previous key window,
        // drag registration and so on), so even if this controller is freed late, a big folder's list does not stay in memory.
        fileList.thawDisplay()
        rawItems = []
        pendingResults = []
        fileList.setItems([], selecting: [])
        fileList.clearCloudStatuses()
    }

    // MARK: Focus across tab switches

    /// Remembers the input focus before switching to another tab.
    func saveFocus() {
        savedFirstResponder = nil
        savedAddressDraft = addressBar.draft
        guard savedAddressDraft == nil, let window = view.window else { return }
        var responder: NSResponder? = window.firstResponder
        // While a text field is being edited, the first responder is the window's shared field editor. Remember the field that owns it.
        if let editor = responder as? NSTextView, editor.isFieldEditor { responder = editor.delegate as? NSResponder }
        if let saved = responder as? NSView, saved.isDescendant(of: view) { savedFirstResponder = saved }
    }

    /// Back on this tab. Restore the remembered focus, or put it in the file list.
    func restoreFocus() {
        defer { savedFirstResponder = nil; savedAddressDraft = nil }
        if let draft = savedAddressDraft {
            addressBar.resumeEditing(draft)
            return
        }
        if let saved = savedFirstResponder, let window = view.window, saved.window === window,
           window.makeFirstResponder(saved) {
            return
        }
        fileList.focus()
    }

    // MARK: Navigation (N1, N2, N5)

    func navigate(to url: URL) {
        let target = Location.isThisMac(url) ? url : url.standardizedFileURL
        let from = currentURL
        history.visit(target)
        didChangeLocation(selecting: [from])
    }

    private func didChangeLocation(selecting: [URL]) {
        cancelSearch(clearField: true)
        loadCurrent(selecting: selecting)
        updateChrome()
    }

    @objc func goBack(_ sender: Any?) {
        let from = currentURL
        guard history.goBack() != nil else { return }
        didChangeLocation(selecting: [from])
    }

    @objc func goForward(_ sender: Any?) {
        let from = currentURL
        guard history.goForward() != nil else { return }
        didChangeLocation(selecting: [from])
    }

    /// Ends a search if one is running. Goes no higher than the root ("/") and This Mac (N2).
    var canGoUp: Bool {
        guard !isThisMac else { return false }
        return isSearching || AddressResolver.parent(of: currentURL) != nil
    }

    @objc func goUp(_ sender: Any?) {
        guard canGoUp else { return }
        if isSearching { endSearch(); return }
        guard let parent = AddressResolver.parent(of: currentURL) else { return }
        navigate(to: parent)
    }

    @objc func goToFolder(_ sender: Any?) {
        guard let url = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        navigate(to: url)
    }

    func openTab(at url: URL) {
        guard let window = view.window else { return }
        AppDelegate.shared.openTab(in: window, at: url)
    }

    private func submitAddress(_ text: String) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { fileList.focus(); return }
        if ["내 mac", "내 pc", "내 컴퓨터", "this pc", "this mac"].contains(input.lowercased()) {
            navigate(to: Location.thisMac)
            fileList.focus()
            return
        }
        let base = isThisMac ? Location.home : currentURL
        guard let url = AddressResolver.resolve(input, relativeTo: base) else {
            let alert = NSAlert()
            alert.messageText = L("Can’t find “%@”.", input)
            alert.informativeText = L("Check the spelling and try again.")
            alert.alertStyle = .warning
            if let window = view.window {
                alert.beginSheetModal(for: window) { [weak self] _ in
                    self?.addressBar.beginEditing(text: input)
                }
            }
            return
        }
        if (try? FileItem.load(url))?.isNavigable == true {
            navigate(to: url)
        } else {
            openFiles([url])
        }
        fileList.focus()
    }

    // MARK: Loading the list (N3)

    /// Rereads the current folder, or reruns the search while searching.
    func reload(selecting: [URL]? = nil, rename: URL? = nil) {
        // Keep work that finishes late in a closed tab from turning watching or search back on (RD-M1).
        guard !isClosed else { return }
        if let query = searchQuery {
            startSearch(query)
            return
        }
        loadCurrent(selecting: selecting ?? fileList.selectedURLs, rename: rename)
    }

    /// Folder that could not be read for lack of permission. Protected folders such as the Trash need Full Disk Access.
    /// After turning access on in Settings and coming back to the app, it rereads automatically.
    private var deniedLocation: URL?

    private func showPermissionDenied(_ url: URL) {
        deniedLocation = url
        let name = FileManager.default.displayName(atPath: url.path)
        fileList.showMessage(L("You don’t have permission to view “%@”. Turn on Explorer in System Settings > Privacy & Security > Full Disk Access to open it.", name),
                             action: L("Open Full Disk Access")) {
            if let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                NSWorkspace.shared.open(settings)
            }
        }
        if deniedObserver == nil {
            deniedObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let denied = self.deniedLocation, Location.same(denied, self.currentURL) else { return }
                    self.deniedLocation = nil
                    self.reload()
                }
            }
        }
    }

    private var deniedObserver: NSObjectProtocol?

    @objc func refresh(_ sender: Any?) {
        IconCache.shared.invalidate()
        if isThisMac { thisMacView.reload() }
        navPane.refreshTree(nil)
        reload()
    }

    /// When the location last changed. Rapid moves skip the crossfade.
    private var lastNavigationAt: CFTimeInterval = 0
    /// Whether this move crossfades the list. false during rapid moves.
    private var animatesNextSwap = true

    /// Called when the location changes. During rapid moves it also removes the running transition.
    private func noteNavigation() {
        let rapid = UI.isRapid(since: &lastNavigationAt)
        // When a tab first fills, the tab switch crossfades the whole view once. Crossfading the list inside it too overlaps the two,
        // so list rows appear after the address row and headers, faint, and darken all at once at the end.
        animatesNextSwap = hasLoadedContents && !rapid
        if rapid {
            UI.cancelCrossfade(fileList.containerView)
            UI.cancelCrossfade(centerContainer)
        }
    }

    /// If the new folder is read within this time, switch straight to it without showing an empty list and "Loading…".
    static let loadingRevealDelay: TimeInterval = 0.15

    /// Reading is taking a while. Remove the cover over the previous look and show the empty list and "Loading…".
    private func showLoading() {
        if animatesNextSwap { UI.crossfade(fileList.containerView, duration: UI.Transition.navigation) }
        fileList.thawDisplay()
        statusBar.setActivity(L("Loading…"))
        updateStatus()
    }

    private func loadCurrent(selecting: [URL], rename: URL? = nil) {
        guard !isClosed else { return }
        watcher?.stop()
        watcher = nil
        loadGeneration += 1
        if isThisMac {
            if thisMacView.isHidden {
                noteNavigation()
                if animatesNextSwap { UI.crossfade(centerContainer) }
            }
            fileList.thawDisplay()
            thisMacView.reload()
            thisMacView.isHidden = false
            fileList.containerView.isHidden = true
            rawItems = []
            listedLocation = nil
            stopCloudStatus(clear: true)
            fileList.setItems([], selecting: [])
            updateStatus()
            contentsDidLoad()
            return
        }
        // On a new location, clear the old list and selection before reading the new one,
        // so commands such as delete or cut never hit the old folder's items while a slow folder loads (H3).
        let key = Location.key(currentURL)
        let generation = loadGeneration
        if listedLocation != key {
            noteNavigation()
            listedLocation = nil
            // Clear the list at once but keep its look for a moment, so quick folders don't flash an empty list
            // and "Loading…". If it takes long, they show then.
            fileList.freezeDisplay()
            stopCloudStatus(clear: true)
            rawItems = []
            fileList.setItems([], selecting: [])
            fileList.showMessage(nil)
            updateCommandState()
            if fileList.isDisplayFrozen {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.loadingRevealDelay) { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, generation == self.loadGeneration, self.listedLocation == nil else { return }
                        self.showLoading()
                    }
                }
            } else {
                showLoading()
            }
        }
        if !thisMacView.isHidden, animatesNextSwap { UI.crossfade(centerContainer) }
        thisMacView.isHidden = true
        fileList.containerView.isHidden = false

        let url = currentURL
        let showHidden = state.showHidden
        let order = sortOrder
        // On a new location, look up icons for the first visible rows in advance. Rereading the same folder finds them in the cache.
        let prerendersIcons = fileList.isDisplayFrozen
        Task { [weak self] in
            let (result, icons) = await Task.detached(priority: .userInitiated) { () -> (Result<[FileItem], Error>, PrerenderedIcons?) in
                let result = Result { FileSorter.sorted(try DirectoryLister.contents(of: url, showHidden: showHidden), by: order) }
                guard prerendersIcons, case .success(let items) = result else { return (result, nil) }
                return (result, IconCache.prerender(items.prefix(60).map(\.url)))
            }.value
            guard let self, generation == self.loadGeneration else { return }
            if let icons { IconCache.shared.store(icons) }
            // On a new location, ease from the previous list (or "Loading") to the new one. Rereading the same folder switches at once.
            if self.listedLocation != key, self.animatesNextSwap {
                UI.crossfade(self.fileList.containerView, duration: UI.Transition.navigation)
            }
            self.listedLocation = key
            self.statusBar.setActivity(nil)
            // Remove the cover in the same pass that puts the new list in below.
            self.fileList.thawDisplay()
            switch result {
            case .success(let items):
                self.rawItems = items
                self.applyItems(selecting: selecting, alreadySortedBy: order)
                if let origin = self.pendingScrollOrigin {
                    self.pendingScrollOrigin = nil
                    self.fileList.scroll(to: origin)
                }
                if self.revealsSelection {
                    self.revealsSelection = false
                    self.fileList.select(self.fileList.selectedURLs, notify: false)
                }
                self.fileList.showMessage(items.isEmpty ? L("This folder is empty.") : nil)
                if let rename { self.fileList.beginRename(rename) }
                self.startCloudStatus()
            case .failure(let error):
                self.stopCloudStatus(clear: true)
                self.rawItems = []
                self.applyItems(selecting: [])
                if FileAccess.isPermissionDenied(error) {
                    self.showPermissionDenied(url)
                } else {
                    self.fileList.showMessage(error.localizedDescription)
                }
            }
            self.contentsDidLoad()
        }
        watcher = DirectoryWatcher(url: url) { [weak self] in
            MainActor.assumeIsolated { self?.directoryDidChange() }
        }
    }

    private func directoryDidChange() {
        guard !isSearching, !fileList.isRenaming else { return }
        IconCache.shared.invalidate()
        navPane.refreshTree([currentURL])
        reload()
    }

    /// Sorts the items and puts them in the list (V2: folders first, natural order).
    /// rawItems itself becomes the sorted array so the list shares one storage. Keeping a separate unsorted array would
    /// double the item arrays in big folders. When the sort order changes, just sort this array again.
    private func applyItems(selecting: [URL], alreadySortedBy order: ExplorerCore.SortOrder? = nil) {
        if order != sortOrder { rawItems = FileSorter.sorted(rawItems, by: sortOrder) }
        fileList.setItems(rawItems, selecting: selecting)
        updateStatus()
    }

    // MARK: Search (S1, S2)

    @objc private func searchFieldChanged(_ sender: NSSearchField) {
        let query = sender.stringValue.trimmingCharacters(in: .whitespaces)
        searchBox.updateWidth()
        if query.isEmpty {
            if isSearching { endSearch() }
        } else {
            startSearch(query)
        }
    }

    private func startSearch(_ query: String) {
        guard !isThisMac, !isClosed else { return }
        fileList.thawDisplay()
        search?.cancel()
        watcher?.stop()
        watcher = nil
        loadGeneration += 1
        let generation = loadGeneration
        searchQuery = query
        stopCloudStatus(clear: false)
        rawItems = []
        pendingResults = []
        listedLocation = nil
        fileList.showsFolderColumn = true
        applyItems(selecting: [])
        fileList.showMessage(nil)
        statusBar.setActivity(L("Searching…"))
        updateChrome()

        let finder = FileSearch(root: currentURL, query: query, showHidden: state.showHidden)
        search = finder
        // Closing the window cancels the search in tearDown, so a strong reference is enough.
        let browser = self
        Task.detached(priority: .userInitiated) {
            finder.run { batch in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { browser.appendSearchResults(batch, generation: generation) }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { browser.searchDidFinish(generation: generation) }
            }
        }
    }

    /// Search result batches are collected instead of drawn at once: once every 0.3 s, sorted in the background.
    private func appendSearchResults(_ batch: [FileItem], generation: Int) {
        guard generation == loadGeneration, isSearching else { return }
        pendingResults.append(contentsOf: batch)
        statusBar.setActivity(L("Searching… %d found", rawItems.count + pendingResults.count))
        guard searchFlushGeneration != generation else { return }
        searchFlushGeneration = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.searchFlushGeneration == generation { self.searchFlushGeneration = nil }
                self.flushSearchResults(generation: generation, finished: false)
            }
        }
    }

    /// Merges the collected results, sorts them in the background and puts them on screen. Results arriving during the sort merge after it ends.
    private func flushSearchResults(generation: Int, finished: Bool) {
        guard generation == loadGeneration, isSearching, searchSortGeneration != generation else { return }
        guard !pendingResults.isEmpty else {
            if finished { finishSearchDisplay() }
            return
        }
        let combined = rawItems + pendingResults
        pendingResults = []
        searchSortGeneration = generation
        let order = sortOrder
        Task { [weak self] in
            let sorted = await Task.detached(priority: .userInitiated) { FileSorter.sorted(combined, by: order) }.value
            guard let self else { return }
            if self.searchSortGeneration == generation { self.searchSortGeneration = nil }
            guard generation == self.loadGeneration, self.isSearching else {
                // The previous generation's sort finished. Send out the current search results that piled up meanwhile.
                if self.isSearching {
                    self.flushSearchResults(generation: self.loadGeneration, finished: self.search == nil)
                }
                return
            }
            // One sorted array shared with the list (as in applyItems).
            self.rawItems = sorted
            if order == self.sortOrder {
                self.fileList.setItems(sorted, selecting: self.fileList.selectedURLs)
                self.updateStatus()
            } else {
                self.applyItems(selecting: self.fileList.selectedURLs)
            }
            let done = self.search == nil
            if !self.pendingResults.isEmpty || done {
                self.flushSearchResults(generation: generation, finished: done)
            }
        }
    }

    private func searchDidFinish(generation: Int) {
        guard generation == loadGeneration, isSearching else { return }
        search = nil
        if pendingResults.isEmpty && searchSortGeneration != generation {
            finishSearchDisplay()
        } else {
            flushSearchResults(generation: generation, finished: true)
        }
    }

    private func finishSearchDisplay() {
        statusBar.setActivity(nil)
        fileList.showMessage(rawItems.isEmpty ? L("No items match your search.") : nil)
        startCloudStatus()
    }

    // MARK: Cloud sync status

    /// Only cloud folders get "Download Now" and "Free Up Space" in the menu.
    var showsCloudActions: Bool { fileList.showsStatusColumn && !isThisMac }

    /// Whether the selection has anything to download. Items whose status is not read yet count as yes.
    var canDownloadSelection: Bool {
        showsCloudActions && fileList.selectedItems.contains { item in
            guard let state = fileList.cloudStatuses[item.url]?.state else { return true }
            return state == .onlineOnly || state == .partiallyOnline
        }
    }

    /// Whether the selection has content on this Mac. Items whose status is not read yet count as yes.
    var canFreeUpSelection: Bool {
        showsCloudActions && fileList.selectedItems.contains { item in
            guard let state = fileList.cloudStatuses[item.url]?.state else { return true }
            return state == .local || state == .partiallyOnline || state == .syncing
        }
    }

    @objc func downloadCloudItems(_ sender: Any?) {
        let urls = fileList.selectedURLs
        guard showsCloudActions, !urls.isEmpty else { return }
        let now = Date()
        for url in urls { requestedDownloads[url] = now }
        refreshCloudStatus(first: urls)
        Task { [weak self] in
            let failures = await Task.detached(priority: .userInitiated) { () -> [CloudActions.Failure] in
                var failures: [CloudActions.Failure] = []
                CloudActions.download(urls, failures: &failures)
                return failures
            }.value
            guard let self, !self.isClosed else { return }
            for failure in failures { self.requestedDownloads[failure.url] = nil }
            self.refreshCloudStatus(first: urls)
            self.reportCloudFailures(failures, title: L("Some items couldn’t be downloaded."))
        }
    }

    @objc func freeUpCloudSpace(_ sender: Any?) {
        let urls = fileList.selectedURLs
        guard showsCloudActions, !urls.isEmpty else { return }
        for url in urls {
            requestedDownloads[url] = nil
            pendingOpens.remove(url)
        }
        Task { [weak self] in
            let failures = await Task.detached(priority: .userInitiated) { () -> [CloudActions.Failure] in
                var failures: [CloudActions.Failure] = []
                CloudActions.freeUpSpace(urls, failures: &failures)
                return failures
            }.value
            guard let self, !self.isClosed else { return }
            self.refreshCloudStatus(first: urls)
            self.reportCloudFailures(failures, title: L("Couldn’t free up space for some items."))
        }
    }

    /// Opens files with app, or each with its default app. An app given an online-only file hangs until the system has
    /// downloaded it, so download first, show the file as syncing meanwhile, and open it when it is here.
    func openFiles(_ urls: [URL], with app: URL? = nil) {
        func openNow() {
            if let app {
                NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } else {
                for url in urls { NSWorkspace.shared.open(url) }
            }
        }
        let online = urls.filter(CloudStatusReader.isPlaceholderFile)
        guard !online.isEmpty else { return openNow() }
        guard pendingOpens.isDisjoint(with: online) else { return }
        pendingOpens.formUnion(online)
        let now = Date()
        for url in online { requestedDownloads[url] = now }
        refreshCloudStatus(first: online)
        // Holds self on purpose: the file still opens if this tab is closed or shows another folder by then.
        Task {
            var failures: [CloudActions.Failure] = []
            await withTaskGroup(of: CloudActions.Failure?.self) { group in
                for url in online {
                    group.addTask {
                        do { try await CloudActions.downloadAndWait(url); return nil }
                        catch { return CloudActions.Failure(url: url, message: error.localizedDescription) }
                    }
                }
                for await failure in group { if let failure { failures.append(failure) } }
            }
            let wanted = pendingOpens.isSuperset(of: online)
            pendingOpens.subtract(online)
            for url in online { requestedDownloads[url] = nil }
            if !isClosed { refreshCloudStatus(first: online.filter { listsItem($0) }) }
            guard wanted else { return }
            if failures.isEmpty { openNow() }
            else { reportCloudFailures(failures, title: L("Some items couldn’t be downloaded.")) }
        }
    }

    /// Shows the file the panel is downloading as syncing. Once it is done or no longer shown, the system's own status counts.
    func trackQuickLookDownload() {
        let shown = quickLookURLs.count == 1 && CloudStatusReader.isPlaceholderFile(quickLookURLs[0]) ? quickLookURLs[0] : nil
        guard shown != quickLookDownload else { return }
        let previous = quickLookDownload
        quickLookDownload = shown
        if let previous { requestedDownloads[previous] = nil }
        if let shown { requestedDownloads[shown] = Date() }
        guard !isClosed else { return }
        refreshCloudStatus(first: [shown, previous].compactMap { $0 }.filter { listsItem($0) })
    }

    private func listsItem(_ url: URL) -> Bool { fileList.items.contains { $0.url == url } }

    /// Shows up to 5 failed items with their names and reasons.
    private func reportCloudFailures(_ failures: [CloudActions.Failure], title: String) {
        guard !failures.isEmpty, let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        var lines = failures.prefix(5).map { "\($0.url.lastPathComponent): \($0.message)" }
        if failures.count > 5 { lines.append(L("  and %d more", failures.count - 5).trimmingCharacters(in: .whitespaces)) }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: L("OK"))
        alert.beginSheetModal(for: window)
    }

    /// Rereads the items just changed first and the rest after. A new loader request drops the previous one, so the whole list goes in again.
    private func refreshCloudStatus(first urls: [URL]) {
        guard showsCloudActions else { return }
        cloudPollTimer?.invalidate()
        cloudPollTimer = nil
        let changed = Set(urls)
        loadCloudStatus(urls + fileList.urlsVisibleFirst.filter { !changed.contains($0) })
    }

    /// Shows items with a pending download as syncing until they are fully down. Forgets them once done or after 30 minutes.
    private func markingRequestedDownloads(_ batch: CloudStatusBatch) -> CloudStatusBatch {
        guard !requestedDownloads.isEmpty else { return batch }
        var statuses = batch.statuses
        for url in batch.checked {
            guard let requested = requestedDownloads[url] else { continue }
            guard let status = statuses[url], status.state == .onlineOnly || status.state == .partiallyOnline,
                  Date().timeIntervalSince(requested) < 30 * 60 else {
                requestedDownloads[url] = nil
                continue
            }
            statuses[url] = CloudStatus(state: .syncing, isShared: status.isShared)
        }
        return CloudStatusBatch(statuses: statuses, checked: batch.checked)
    }

    /// Fills in statuses in the background after the list shows. Reads nothing outside cloud folders.
    private func startCloudStatus() {
        cloudPollTimer?.invalidate()
        cloudPollTimer = nil
        guard !isClosed, !isThisMac, CloudStatusReader.isCloudLocation(currentURL) else {
            stopCloudStatus(clear: true)
            return
        }
        fileList.showsStatusColumn = true
        fileList.retainCloudStatuses(for: Set(rawItems.map(\.url)))
        loadCloudStatus(fileList.urlsVisibleFirst)
    }

    private func loadCloudStatus(_ urls: [URL]) {
        let generation = loadGeneration
        cloudLoader.load(urls, onBatch: { [weak self] batch in
            MainActor.assumeIsolated {
                guard let self, generation == self.loadGeneration else { return }
                self.fileList.applyCloudStatus(self.markingRequestedDownloads(batch))
            }
        }, onFinish: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, generation == self.loadGeneration else { return }
                self.scheduleCloudPoll()
            }
        })
    }

    /// Folder watching cannot see upload progress, so only syncing items are reread every 2.5 s. Stops once all are done.
    private func scheduleCloudPoll() {
        cloudPollTimer?.invalidate()
        cloudPollTimer = nil
        let listed = Set(fileList.items.map(\.url))
        let syncing = fileList.cloudStatuses.filter { $0.value.needsPolling && listed.contains($0.key) }.map(\.key)
        guard !syncing.isEmpty, !isClosed else { return }
        let generation = loadGeneration
        cloudPollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, generation == self.loadGeneration, !self.isClosed else { return }
                self.loadCloudStatus(syncing)
            }
        }
    }

    private func stopCloudStatus(clear: Bool) {
        cloudLoader.cancel()
        cloudPollTimer?.invalidate()
        cloudPollTimer = nil
        if clear {
            requestedDownloads = [:]
            fileList.clearCloudStatuses()
            fileList.showsStatusColumn = false
        }
    }

    /// Ends the search and returns to the folder listing.
    func endSearch() {
        cancelSearch(clearField: true)
        loadCurrent(selecting: [])
        updateChrome()
    }

    private func cancelSearch(clearField: Bool) {
        search?.cancel()
        search = nil
        pendingResults = []
        if searchQuery != nil { listedLocation = nil }
        searchQuery = nil
        fileList.showsFolderColumn = false
        statusBar.setActivity(nil)
        if clearField { searchField.stringValue = ""; searchBox.updateWidth() }
    }

    // MARK: Updating the view

    func updateChrome() {
        backButton.isEnabled = history.canGoBack
        forwardButton.isEnabled = history.canGoForward
        upButton.isEnabled = canGoUp
        searchField.isEnabled = !isThisMac

        let title: String
        if isThisMac {
            title = L("This Mac")
            tabIcon = ThisMacView.computerIcon
            tabToolTip = L("This Mac")
            addressBar.setLocation(crumbs: [Breadcrumb(title: L("This Mac"), url: Location.thisMac)],
                                   path: L("This Mac"), icon: tabIcon)
        } else {
            let crumbs = AddressResolver.breadcrumbs(for: currentURL)
            title = crumbs.last?.title ?? currentURL.lastPathComponent
            tabIcon = IconCache.shared.icon(for: currentURL, side: 16)
            tabToolTip = AddressResolver.displayPath(for: currentURL)
            addressBar.setLocation(crumbs: crumbs, path: AddressResolver.displayPath(for: currentURL), icon: tabIcon)
        }
        searchField.placeholderString = isThisMac ? L("Search") : L("Search %@", title)
        windowTitle = isSearching ? L("Search Results in %@", title) : title
        tabTitle = windowTitle
        navPane.select(url: currentURL)
        updateCommandState()
        onChromeChange?(self)
    }

    func updateStatus() {
        // While the previous list's look is covered, leave the status bar alone too. It catches up when the new list goes in.
        guard !fileList.isDisplayFrozen else { return }
        let selected = fileList.selectedItems
        let bytes = selected.reduce(Int64(0)) { $0 + ($1.isNavigable ? 0 : ($1.size ?? 0)) }
        let count = isThisMac ? thisMacView.itemCount : fileList.items.count
        statusBar.update(count: count, selectedCount: selected.count,
                         selectedSize: bytes > 0 ? Formats.humanSize(bytes) : nil)
        statusBar.setMode(viewMode)
    }

    func updateCommandState() {
        let selected = fileList.selectedItems
        commandBar.update(hasSelection: !selected.isEmpty && !isThisMac,
                          singleSelection: selected.count == 1 && !isThisMac,
                          canPaste: ClipboardBridge.canPaste && !isThisMac,
                          canCreate: true)
    }

    func setViewMode(_ mode: ViewMode) {
        if mode != viewMode { UI.crossfade(fileList.containerView, duration: UI.Transition.layout) }
        viewMode = mode
        fileList.mode = mode
        statusBar.setMode(mode)
    }

    func setSortOrder(_ order: ExplorerCore.SortOrder) {
        sortOrder = order
        fileList.updateSortIndicator(order)
        applyItems(selecting: fileList.selectedURLs)
    }

    func setPreviewVisible(_ visible: Bool) {
        // Moving the split width frame by frame would relayout the list every time. Crossfade the old and new layouts to keep it light.
        if visible != previewVisible { UI.crossfade(splitView, duration: UI.Transition.layout) }
        previewVisible = visible
        previewPane.isHidden = !visible
        if visible {
            splitView.adjustSubviews()
            splitView.setPosition(max(splitView.bounds.width - 320, 400), ofDividerAt: 1)
            updatePreview()
        } else {
            previewPane.show(nil)
        }
    }

    private func updatePreview() {
        guard previewVisible else { return }
        let selected = fileList.selectedItems
        previewPane.show(selected.count == 1 ? selected[0] : nil)
    }

    // MARK: Notifications

    @objc private func settingsDidChange(_ note: Notification) {
        fileList.showExtensions = state.showExtensions
        reload()
    }

    @objc private func clipboardDidChange(_ note: Notification) {
        fileList.refreshItemAppearance()
        updateCommandState()
    }

    /// A file operation in this or another window finished. Reread those folders in the navigation pane tree (M7).
    @objc private func filesDidChange(_ note: Notification) {
        navPane.refreshTree(note.userInfo?["folders"] as? [URL])
    }

    @objc private func pinsDidChange(_ note: Notification) {
        navPane.reloadPins()
    }

    @objc private func volumesDidChange(_ note: Notification) {
        navPane.reloadVolumes()
        if isThisMac { thisMacView.reload() }
    }

    @objc private func networkLocationsDidChange(_ note: Notification) {
        if isThisMac { thisMacView.reload() }
    }

    // MARK: Mouse back/forward buttons and swipes (N1)

    override func otherMouseDown(with event: NSEvent) {
        switch event.buttonNumber {
        case 3: goBack(nil)
        case 4: goForward(nil)
        default: super.otherMouseDown(with: event)
        }
    }

    override func swipe(with event: NSEvent) {
        if event.deltaX > 0 { goBack(nil) } else if event.deltaX < 0 { goForward(nil) }
    }
}

// MARK: - File list delegate

extension BrowserViewController: FileListDelegate {
    func fileListOpen(_ items: [FileItem], inNewTab: Bool) {
        open(items, inNewTab: inNewTab)
    }

    func fileListSelectionDidChange() {
        ClipboardBridge.syncWithPasteboard()
        updateStatus()
        updateCommandState()
        updatePreview()
        updateQuickLook()
    }

    func fileListMenu(for items: [FileItem]) -> NSMenu? {
        items.isEmpty ? backgroundMenu() : itemMenu(for: items)
    }

    func fileListRename(_ item: FileItem, to newName: String) {
        commitRename(item, to: newName)
    }

    func fileListHandleKey(_ event: NSEvent) -> Bool {
        handleListKey(event)
    }

    func fileListDropDestination() -> URL? {
        isThisMac || isSearching ? nil : currentURL
    }

    func fileListDrop(_ urls: [URL], onto folder: URL, operation: NSDragOperation) -> Bool {
        transfer(urls, to: folder, move: operation == .move)
        return true
    }

    func fileListSortDidChange(_ order: ExplorerCore.SortOrder) {
        setSortOrder(order)
    }
}
