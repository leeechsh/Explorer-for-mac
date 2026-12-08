import AppKit
import ExplorerCore

/// V3 보기 방식. 값은 Cmd+1~4 와 같다.
enum ViewMode: Int, CaseIterable {
    case details = 1, list, mediumIcons, largeIcons

    var title: String {
        switch self {
        case .details: return L("자세히")
        case .list: return L("목록")
        case .mediumIcons: return L("보통 아이콘")
        case .largeIcons: return L("큰 아이콘")
        }
    }
}

/// 탭 하나의 화면. 주소 표시줄, 명령 모음, 탐색 창, 파일 목록, 미리 보기 창, 상태 표시줄.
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
    /// "지금 다운로드"를 요청한 항목과 요청 시각. 폴더는 다 내려받을 때까지 자기 상태가 바뀌지 않으므로
    /// 끝날 때까지(최대 30분) 동기화 중으로 보이고 계속 다시 읽는다.
    private var requestedDownloads: [URL: Date] = [:]
    /// 목록에 내용이 표시된 폴더(Location.key). 검색 결과나 다른 폴더를 보이는 중이면 현재 위치와 다르다.
    private var listedLocation: String?
    /// 화면에 아직 넣지 않은 검색 결과. 몇 묶음씩 모아서 백그라운드에서 정렬한다 (M8).
    private var pendingResults: [FileItem] = []
    /// 0.3초 묶음 타이머와 백그라운드 정렬이 걸린 검색 세대. 이전 세대의 것이 새 검색을 막지 않게 세대로 구분한다 (R2).
    private var searchFlushGeneration: Int?
    private var searchSortGeneration: Int?
    private var didLayoutSplit = false
    /// 탐색 창 기본 폭. Finder 사이드바와 비슷하게 좁게 둔다.
    static let defaultNavWidth: CGFloat = 200

    // 화면 요소. 모두 lazy 다: 풀어 놓은 탭(화면을 아직 만들지 않은 컨트롤러)은 이것들을 만들지 않아야 가볍다.
    private lazy var backButton = UI.circleButton("arrow.left", tip: L("뒤로 (⌘[)"), target: self, action: #selector(goBack(_:)))
    private lazy var forwardButton = UI.circleButton("arrow.right", tip: L("앞으로 (⌘])"), target: self, action: #selector(goForward(_:)))
    private lazy var upButton = UI.circleButton("arrow.up", tip: L("상위 폴더 (⌥↑)"), target: self, action: #selector(goUp(_:)))
    private lazy var refreshButton = UI.circleButton("arrow.clockwise", tip: L("새로 고침 (F5)"), target: self, action: #selector(refresh(_:)))
    private(set) lazy var addressBar = AddressBar()
    private(set) lazy var searchField = ThemedSearchField()
    private lazy var searchBox = SearchBox(field: searchField)
    private(set) lazy var commandBar = CommandBar(browser: self)
    private(set) lazy var navPane = NavigationPane()
    private(set) lazy var fileList = FileListController()
    private(set) lazy var thisMacView = ThisMacView()
    private(set) lazy var previewPane = PreviewPane()
    private(set) lazy var statusBar = StatusBar()
    private lazy var splitView = ThemedSplitView()
    private lazy var centerContainer = FillView(Theme.contentBackground)

    /// 탭 이름·아이콘·창 제목이 바뀌었다. 탭 관리자가 탭 줄을 다시 그린다.
    var onChromeChange: ((BrowserViewController) -> Void)?
    /// 다른 탭으로 바꿀 때의 입력 포커스. 이 탭으로 돌아오면 되살린다.
    weak var savedFirstResponder: NSView?
    /// 다른 탭으로 바꿀 때 주소 표시줄에서 편집 중이던 입력. 돌아오면 이어서 편집한다 (RD-L1).
    private var savedAddressDraft: AddressBar.Draft?
    private(set) var tabTitle = ""
    private(set) var tabIcon = NSImage()
    private(set) var tabToolTip = ""
    private(set) var windowTitle = ""

    /// 처음 읽은 목록에서 고를 항목. 다른 앱의 "Finder 에서 보기"로 파일을 받았을 때 쓴다.
    private var initialSelection: [URL]
    /// 처음 고른 항목이 보이도록 목록을 굴린다.
    private var revealsSelection = false

    init(url: URL, selecting: [URL] = []) {
        history = NavigationHistory(start: Location.isThisMac(url) ? url : url.standardizedFileURL)
        initialSelection = selecting.map(\.standardizedFileURL)
        super.init(nibName: nil, bundle: nil)
    }

    // MARK: 숨은 탭 풀어 놓기

    /// 오래 숨어 있던 탭을 풀어 놓았다가 다시 고를 때 되살리는 상태. 화면은 고를 때 새로 만든다.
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

    /// 풀어 놓은 탭 자리. 화면을 처음 만들 때 이 상태를 되살린다.
    private var restoring: Snapshot?
    /// 다시 읽은 목록에 되살릴 스크롤 위치.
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

    /// 화면을 버려도 잃는 것이 없는가. 검색 결과, 편집 중인 주소·이름, 다운로드 추적은 되살릴 수 없어 그대로 둔다.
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

    // MARK: 화면 구성

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1180, height: 720))
        buildLayout()
    }

    private func buildLayout() {
        let navButtons = NSStackView(views: [backButton, forwardButton, upButton, refreshButton])
        navButtons.spacing = Theme.Space.xs

        searchField.placeholderString = L("검색")
        searchField.sendsSearchStringImmediately = false
        searchField.target = self
        searchField.action = #selector(searchFieldChanged(_:))
        searchField.setAccessibilityLabel(L("검색 상자"))

        // 주소 줄: ← → ↑ ⟳ 원형 버튼, 둥근 주소 상자, 오른쪽 둥근 검색 상자 (DESIGN 1장).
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
        // 탐색 창 기본 폭을 줄이면서 이름을 바꿨다. 예전 폭이 남아 넓게 열리지 않게 한다.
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
            // 풀어 놓았던 탭은 화면을 방금 만들어 아직 배치 전이다. 폭을 정하기 전에 먼저 배치한다.
            (view.superview ?? view).layoutSubtreeIfNeeded()
            // 풀어 놓았던 탭은 창 밖에서 좁게 배치된 폭이 아니라 원래 폭으로 되돌린다.
            if let width = restoring?.navWidth, width >= 150 {
                splitView.setPosition(width, ofDividerAt: 0)
            } else if navPane.frame.width < 150 {
                splitView.setPosition(Self.defaultNavWidth, ofDividerAt: 0)
            }
            fileList.focus()
            // 미리 보기 창은 분할 보기 폭이 정해진 뒤에 연다.
            if restoring?.previewVisible == true { setPreviewVisible(true) }
            restoring = nil
        }
        updateChrome()
    }

    /// 처음 연 폴더를 다 읽었는가. 새 탭은 그때까지 이전 탭 화면을 남겨 빈 목록이 한 번 그려지며 깜박이지 않게 한다.
    private(set) var hasLoadedContents = false
    private var contentsWaiters: [() -> Void] = []

    /// 처음 연 폴더를 다 읽으면 (이미 읽었으면 바로) 부른다.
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

    /// 창이 닫혀 tearDown 을 마쳤다. 닫힌 창에 질문을 띄우지 않는 데 쓴다 (R3).
    private(set) var isClosed = false

    /// 창이 닫힐 때 백그라운드 작업과 감시를 멈춘다.
    func tearDown() {
        isClosed = true
        contentsWaiters = []
        // 화면을 만들지 않은 탭(풀어 놓은 탭)은 정리할 것이 없다. 여기서 화면 요소를 부르면 새로 만들어 버린다.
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
        // 닫힌 탭의 항목 목록을 바로 놓는다. AppKit 이 닫힌 창을 한동안 붙잡고 있어(NSApp 의 이전 키 창,
        // 끌어 놓기 등록 등) 이 컨트롤러가 늦게 해제되더라도 큰 폴더의 목록이 메모리에 남지 않게 한다.
        fileList.thawDisplay()
        rawItems = []
        pendingResults = []
        fileList.setItems([], selecting: [])
        fileList.clearCloudStatuses()
    }

    // MARK: 탭 전환 포커스

    /// 다른 탭으로 바꾸기 전에 입력 포커스를 기억한다.
    func saveFocus() {
        savedFirstResponder = nil
        savedAddressDraft = addressBar.draft
        guard savedAddressDraft == nil, let window = view.window else { return }
        var responder: NSResponder? = window.firstResponder
        // 입력 칸을 편집하는 중이면 첫 응답자는 창이 함께 쓰는 field editor 다. 그 주인인 입력 칸을 기억한다.
        if let editor = responder as? NSTextView, editor.isFieldEditor { responder = editor.delegate as? NSResponder }
        if let saved = responder as? NSView, saved.isDescendant(of: view) { savedFirstResponder = saved }
    }

    /// 이 탭으로 돌아왔다. 기억한 포커스를 되살리고 없으면 파일 목록에 둔다.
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

    // MARK: 이동 (N1, N2, N5)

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

    /// 검색 중이면 검색을 끝낸다. 루트("/")와 내 Mac 에서는 더 올라가지 않는다 (N2).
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
            alert.messageText = L("'%@'을(를) 찾을 수 없습니다.", input)
            alert.informativeText = L("철자를 확인하고 다시 시도하세요.")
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
            NSWorkspace.shared.open(url)
        }
        fileList.focus()
    }

    // MARK: 목록 불러오기 (N3)

    /// 현재 폴더를 다시 읽는다. 검색 중이면 검색을 다시 한다.
    func reload(selecting: [URL]? = nil, rename: URL? = nil) {
        // 닫은 탭에서 늦게 끝난 작업이 감시·검색을 다시 켜지 않게 한다 (RD-M1).
        guard !isClosed else { return }
        if let query = searchQuery {
            startSearch(query)
            return
        }
        loadCurrent(selecting: selecting ?? fileList.selectedURLs, rename: rename)
    }

    /// 권한이 없어 읽지 못한 폴더. 휴지통 같은 보호 폴더는 전체 디스크 접근 권한이 있어야 열린다.
    /// 설정에서 권한을 켜고 앱으로 돌아오면 저절로 다시 읽는다.
    private var deniedLocation: URL?

    private func showPermissionDenied(_ url: URL) {
        deniedLocation = url
        let name = FileManager.default.displayName(atPath: url.path)
        fileList.showMessage(L("“%@” 폴더를 볼 권한이 없습니다. 시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에서 Explorer를 켜면 열 수 있습니다.", name),
                             action: L("전체 디스크 접근 권한 열기")) {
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

    /// 직전에 위치를 옮긴 시각. 연달아 옮기면 전환을 섞지 않는다.
    private var lastNavigationAt: CFTimeInterval = 0
    /// 이번 이동에서 목록을 섞어 바꿀지. 연달아 옮기는 중이면 false.
    private var animatesNextSwap = true

    /// 위치를 옮길 때 부른다. 연달아 옮기는 중이면 진행 중인 전환도 거둔다.
    private func noteNavigation() {
        let rapid = UI.isRapid(since: &lastNavigationAt)
        // 탭을 처음 채울 때는 탭 전환이 화면 전체를 한 번 섞어 바꾼다. 안에서 목록을 또 섞으면 두 전환이 겹쳐
        // 목록 줄이 주소 줄·머리글보다 늦게, 흐리게 나타났다가 끝에 한꺼번에 진해진다.
        animatesNextSwap = hasLoadedContents && !rapid
        if rapid {
            UI.cancelCrossfade(fileList.containerView)
            UI.cancelCrossfade(centerContainer)
        }
    }

    /// 새 폴더가 이만큼 안에 읽히면 빈 목록과 "불러오는 중…" 을 보이지 않고 바로 바꾼다.
    static let loadingRevealDelay: TimeInterval = 0.15

    /// 읽는 데 시간이 걸린다. 덮어 둔 이전 모습을 걷고 빈 목록과 "불러오는 중…" 을 보인다.
    private func showLoading() {
        if animatesNextSwap { UI.crossfade(fileList.containerView, duration: UI.Transition.navigation) }
        fileList.thawDisplay()
        statusBar.setActivity(L("불러오는 중…"))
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
        // 다른 위치로 왔으면 새 목록을 읽기 전에 이전 목록과 선택을 비운다.
        // 그래야 느린 폴더를 읽는 동안 삭제·잘라내기 같은 명령이 이전 폴더 항목에 가지 않는다 (H3).
        let key = Location.key(currentURL)
        let generation = loadGeneration
        if listedLocation != key {
            noteNavigation()
            listedLocation = nil
            // 목록은 바로 비우되, 보이는 모습은 잠시 그대로 둔다. 금방 읽히는 폴더에서 빈 목록과
            // "불러오는 중…" 이 한 번 그려졌다 사라지며 깜박이지 않게 한다. 오래 걸리면 그때 보인다.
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
        // 새 위치면 처음 보일 줄의 아이콘을 미리 찾아 둔다. 같은 폴더를 다시 읽을 때는 이미 캐시에 있다.
        let prerendersIcons = fileList.isDisplayFrozen
        Task { [weak self] in
            let (result, icons) = await Task.detached(priority: .userInitiated) { () -> (Result<[FileItem], Error>, PrerenderedIcons?) in
                let result = Result { FileSorter.sorted(try DirectoryLister.contents(of: url, showHidden: showHidden), by: order) }
                guard prerendersIcons, case .success(let items) = result else { return (result, nil) }
                return (result, IconCache.prerender(items.prefix(60).map(\.url)))
            }.value
            guard let self, generation == self.loadGeneration else { return }
            if let icons { IconCache.shared.store(icons) }
            // 새 위치면 이전 목록(또는 "불러오는 중") 모습에서 새 목록으로 부드럽게 넘어간다. 같은 폴더를 다시 읽을 때는 바로 바꾼다.
            if self.listedLocation != key, self.animatesNextSwap {
                UI.crossfade(self.fileList.containerView, duration: UI.Transition.navigation)
            }
            self.listedLocation = key
            self.statusBar.setActivity(nil)
            // 아래에서 새 목록을 넣는 같은 차례에 덮개를 걷는다.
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
                self.fileList.showMessage(items.isEmpty ? L("이 폴더는 비어 있습니다.") : nil)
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

    /// 정렬해서 목록에 넣는다 (V2: 폴더 우선, 자연 정렬).
    /// rawItems 자체를 정렬된 배열로 바꿔 목록과 같은 저장소를 함께 쓴다. 정렬 전 배열을 따로 두면
    /// 큰 폴더에서 항목 배열이 두 벌이 된다. 정렬 순서가 바뀌면 이 배열을 다시 정렬하면 된다.
    private func applyItems(selecting: [URL], alreadySortedBy order: ExplorerCore.SortOrder? = nil) {
        if order != sortOrder { rawItems = FileSorter.sorted(rawItems, by: sortOrder) }
        fileList.setItems(rawItems, selecting: selecting)
        updateStatus()
    }

    // MARK: 검색 (S1, S2)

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
        statusBar.setActivity(L("검색 중…"))
        updateChrome()

        let finder = FileSearch(root: currentURL, query: query, showHidden: state.showHidden)
        search = finder
        // 창을 닫으면 tearDown 에서 검색을 취소하므로 강한 참조로 충분하다.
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

    /// 검색 결과 묶음은 바로 그리지 않고 모아 둔다. 0.3초마다 한 번, 정렬은 백그라운드에서 한다.
    private func appendSearchResults(_ batch: [FileItem], generation: Int) {
        guard generation == loadGeneration, isSearching else { return }
        pendingResults.append(contentsOf: batch)
        statusBar.setActivity(L("검색 중… %d개 찾음", rawItems.count + pendingResults.count))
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

    /// 모아 둔 결과를 합쳐 백그라운드에서 정렬하고 화면에 넣는다. 정렬 중에 온 결과는 끝난 뒤 다시 합친다.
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
                // 이전 세대 정렬이 끝났다. 그동안 쌓인 현재 검색 결과를 다시 내보낸다.
                if self.isSearching {
                    self.flushSearchResults(generation: self.loadGeneration, finished: self.search == nil)
                }
                return
            }
            // 정렬된 배열 하나를 목록과 함께 쓴다 (applyItems 와 같다).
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
        fileList.showMessage(rawItems.isEmpty ? L("검색 조건과 일치하는 항목이 없습니다.") : nil)
        startCloudStatus()
    }

    // MARK: 클라우드 동기화 상태

    /// 클라우드 폴더에서만 "지금 다운로드"·"공간 확보"를 메뉴에 넣는다.
    var showsCloudActions: Bool { fileList.showsStatusColumn && !isThisMac }

    /// 선택에 내려받을 것이 있는가. 상태를 아직 못 읽은 항목은 있다고 본다.
    var canDownloadSelection: Bool {
        showsCloudActions && fileList.selectedItems.contains { item in
            guard let state = fileList.cloudStatuses[item.url]?.state else { return true }
            return state == .onlineOnly || state == .partiallyOnline
        }
    }

    /// 선택에 이 Mac 에 있는 내용이 있는가. 상태를 아직 못 읽은 항목은 있다고 본다.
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
            self.reportCloudFailures(failures, title: L("일부 항목을 다운로드하지 못했습니다."))
        }
    }

    @objc func freeUpCloudSpace(_ sender: Any?) {
        let urls = fileList.selectedURLs
        guard showsCloudActions, !urls.isEmpty else { return }
        for url in urls { requestedDownloads[url] = nil }
        Task { [weak self] in
            let failures = await Task.detached(priority: .userInitiated) { () -> [CloudActions.Failure] in
                var failures: [CloudActions.Failure] = []
                CloudActions.freeUpSpace(urls, failures: &failures)
                return failures
            }.value
            guard let self, !self.isClosed else { return }
            self.refreshCloudStatus(first: urls)
            self.reportCloudFailures(failures, title: L("일부 항목의 공간을 확보하지 못했습니다."))
        }
    }

    /// 실패한 항목을 최대 5개까지 이름과 이유로 보여 준다.
    private func reportCloudFailures(_ failures: [CloudActions.Failure], title: String) {
        guard !failures.isEmpty, let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        var lines = failures.prefix(5).map { "\($0.url.lastPathComponent): \($0.message)" }
        if failures.count > 5 { lines.append(L("  외 %d개", failures.count - 5).trimmingCharacters(in: .whitespaces)) }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: L("확인"))
        alert.beginSheetModal(for: window)
    }

    /// 방금 바꾼 항목을 먼저, 나머지를 뒤에 다시 읽는다. 로더는 새 요청이 이전 요청을 버리므로 목록 전체를 다시 넣는다.
    private func refreshCloudStatus(first urls: [URL]) {
        guard showsCloudActions else { return }
        cloudPollTimer?.invalidate()
        cloudPollTimer = nil
        let changed = Set(urls)
        loadCloudStatus(urls + fileList.urlsVisibleFirst.filter { !changed.contains($0) })
    }

    /// 다운로드를 요청한 항목이 아직 다 내려오지 않았으면 동기화 중으로 바꿔 보여 준다. 다 내려왔거나 30분이 지나면 잊는다.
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

    /// 목록이 보인 뒤 상태를 백그라운드에서 채운다. 클라우드 폴더가 아니면 아무것도 읽지 않는다.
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

    /// 올리기 진행은 폴더 감시로 알 수 없으므로, 동기화 중인 항목만 2.5초마다 다시 읽는다. 모두 끝나면 멈춘다.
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

    /// 검색을 끝내고 폴더 목록으로 돌아간다.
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

    // MARK: 화면 갱신

    func updateChrome() {
        backButton.isEnabled = history.canGoBack
        forwardButton.isEnabled = history.canGoForward
        upButton.isEnabled = canGoUp
        searchField.isEnabled = !isThisMac

        let title: String
        if isThisMac {
            title = L("내 Mac")
            tabIcon = ThisMacView.computerIcon
            tabToolTip = L("내 Mac")
            addressBar.setLocation(crumbs: [Breadcrumb(title: L("내 Mac"), url: Location.thisMac)],
                                   path: L("내 Mac"), icon: tabIcon)
        } else {
            let crumbs = AddressResolver.breadcrumbs(for: currentURL)
            title = crumbs.last?.title ?? currentURL.lastPathComponent
            tabIcon = IconCache.shared.icon(for: currentURL, side: 16)
            tabToolTip = AddressResolver.displayPath(for: currentURL)
            addressBar.setLocation(crumbs: crumbs, path: AddressResolver.displayPath(for: currentURL), icon: tabIcon)
        }
        searchField.placeholderString = isThisMac ? L("검색") : L("%@ 검색", title)
        windowTitle = isSearching ? L("검색 결과 - %@", title) : title
        tabTitle = windowTitle
        navPane.select(url: currentURL)
        updateCommandState()
        onChromeChange?(self)
    }

    func updateStatus() {
        // 이전 목록 모습을 덮어 둔 동안에는 상태 표시줄도 그대로 둔다. 새 목록을 넣을 때 맞춘다.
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
                          canCreate: !isThisMac)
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
        // 분할 폭을 한 프레임씩 옮기면 목록을 매번 다시 배치해야 한다. 이전·새 배치를 섞어 가볍게 넘어간다.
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

    // MARK: 알림

    @objc private func settingsDidChange(_ note: Notification) {
        fileList.showExtensions = state.showExtensions
        reload()
    }

    @objc private func clipboardDidChange(_ note: Notification) {
        fileList.refreshItemAppearance()
        updateCommandState()
    }

    /// 이 창이나 다른 창의 파일 작업이 끝났다. 탐색 창 트리의 해당 폴더를 다시 읽는다 (M7).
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

    // MARK: 마우스 뒤로/앞으로 버튼, 스와이프 (N1)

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

// MARK: - 파일 목록 위임

extension BrowserViewController: FileListDelegate {
    func fileListOpen(_ items: [FileItem], inNewTab: Bool) {
        open(items, inNewTab: inNewTab)
    }

    func fileListSelectionDidChange() {
        ClipboardBridge.syncWithPasteboard()
        updateStatus()
        updateCommandState()
        updatePreview()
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
