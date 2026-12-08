import AppKit
import ExplorerCore

@MainActor
protocol FileListDelegate: AnyObject {
    func fileListOpen(_ items: [FileItem], inNewTab: Bool)
    func fileListSelectionDidChange()
    func fileListMenu(for items: [FileItem]) -> NSMenu?
    func fileListRename(_ item: FileItem, to newName: String)
    func fileListHandleKey(_ event: NSEvent) -> Bool
    /// 빈 곳에 놓을 때의 대상 폴더. nil 이면 놓을 수 없다.
    func fileListDropDestination() -> URL?
    func fileListDrop(_ urls: [URL], onto folder: URL, operation: NSDragOperation) -> Bool
    func fileListSortDidChange(_ order: ExplorerCore.SortOrder)
}

/// 파일 목록. 자세히 보기는 NSTableView(V1), 나머지 보기는 NSCollectionView(V3).
@MainActor
final class FileListController: NSObject {
    weak var delegate: FileListDelegate?

    let containerView = NSView()
    let tableView = FileTableView()
    let collectionView = FileCollectionView()
    private let tableScroll = OverlayScrollView()
    private let collectionScroll = OverlayScrollView()
    /// 빈 폴더·오류 안내.
    let messageLabel = UI.label("", color: Theme.secondaryText)
    /// 안내 아래의 단추 (예: 전체 디스크 접근 권한 설정 열기).
    private let messageButton = ThemedButton(title: "", symbol: nil, target: nil, action: nil)
    private var messageAction: (() -> Void)?

    /// 목록이 보여 주는 항목. 표·아이콘 보기의 줄은 이것을 읽는다.
    private var shown: [FileItem] = []
    /// 화면을 멈춰 둔 동안 받은 항목. 화면은 이전 줄을 그대로 보이고, 이 항목은 멈춤을 풀 때 넣는다.
    private var pending: (items: [FileItem], selecting: [URL])?
    /// 지금 폴더의 항목. 화면을 멈춰 둔 동안에는 아직 보이지 않는 새 항목(대개 빈 목록)이다.
    var items: [FileItem] { pending?.items ?? shown }
    var mode: ViewMode = .details { didSet { if oldValue != mode { applyMode(from: oldValue) } } }
    var showExtensions = true
    var showsFolderColumn = false {
        didSet { tableView.tableColumns.first { $0.identifier == Column.folder }?.isHidden = !showsFolderColumn }
    }
    /// 클라우드 드라이브 폴더에서만 보인다.
    var showsStatusColumn = false {
        didSet {
            guard showsStatusColumn != oldValue,
                  let index = tableView.tableColumns.firstIndex(where: { $0.identifier == Column.status }) else { return }
            // A layout saved before this column existed restores it last, off to the right of Size.
            if showsStatusColumn, let size = tableView.tableColumns.firstIndex(where: { $0.identifier == Column.size }),
               index > size, let name = tableView.tableColumns.firstIndex(where: { $0.identifier == Column.name }) {
                tableView.moveColumn(index, toColumn: name + 1)
            }
            tableView.tableColumns.first { $0.identifier == Column.status }?.isHidden = !showsStatusColumn
            fitNameColumn()
        }
    }
    /// 동기화 상태. FileItem 과 따로 두어 상태가 바뀌어도 정렬·선택을 건드리지 않고 셀만 다시 칠한다.
    private(set) var cloudStatuses: [URL: CloudStatus] = [:]

    private var activeRename: RenameEditor?
    var isRenaming: Bool { activeRename != nil }
    private var suppressSortCallback = false
    private var suppressSelectionCallback = false

    enum Column {
        static let name = NSUserInterfaceItemIdentifier("name")
        static let date = NSUserInterfaceItemIdentifier("dateModified")
        static let type = NSUserInterfaceItemIdentifier("type")
        static let size = NSUserInterfaceItemIdentifier("size")
        static let folder = NSUserInterfaceItemIdentifier("folder")
        static let status = NSUserInterfaceItemIdentifier("cloudStatus")
    }

    var activeView: NSView { mode == .details ? tableView : collectionView }

    override init() {
        super.init()
        setUpTable()
        setUpCollection()
        UI.pin(tableScroll, to: containerView)
        UI.pin(collectionScroll, to: containerView)
        containerView.addSubview(messageLabel)
        messageLabel.alignment = .center
        // 빈 폴더 안내는 가운데 (DESIGN 4장).
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: containerView.centerYAnchor, constant: -20),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: containerView.widthAnchor, constant: -40),
        ])
        messageLabel.isHidden = true
        messageLabel.maximumNumberOfLines = 0
        messageLabel.lineBreakMode = .byWordWrapping
        messageLabel.preferredMaxLayoutWidth = 420
        containerView.addSubview(messageButton)
        messageButton.isAccent = true
        messageButton.horizontalPadding = 14
        messageButton.fixedHeight = 32
        messageButton.target = self
        messageButton.action = #selector(messageButtonPressed(_:))
        messageButton.isHidden = true
        NSLayoutConstraint.activate([
            messageButton.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            messageButton.topAnchor.constraint(equalTo: messageLabel.bottomAnchor, constant: Theme.Space.m),
        ])
        applyMode(from: mode)
    }

    // MARK: 설정

    /// 줄 하이라이트가 목록 양옆에서 떨어지는 거리.
    static let rowInset: CGFloat = Theme.Space.s
    /// 이름 열의 아이콘(과 머리글 글자)이 목록 왼쪽에서 떨어지는 거리. 하이라이트 안쪽으로 8.
    static let nameInset: CGFloat = rowInset + Theme.Space.s

    private func setUpTable() {
        tableView.listController = self
        tableView.style = .plain
        tableView.rowHeight = Theme.Metric.rowHeight
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = Theme.contentBackground
        tableView.gridStyleMask = []
        tableView.headerView = ThemedHeaderView(
            frame: NSRect(x: 0, y: 0, width: 0, height: ThemedHeaderView.titleHeight + ThemedHeaderView.bottomGap))
        tableView.allowsMultipleSelection = true
        tableView.allowsEmptySelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.allowsTypeSelect = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.doubleAction = #selector(tableDoubleClicked(_:))
        tableView.setAccessibilityLabel(L("파일 목록"))

        addColumn(Column.name, L("이름"), width: 320, sortKey: .name)
        addColumn(Column.status, L("상태"), width: Self.statusWidth, sortKey: nil)
        if let status = tableView.tableColumns.last {
            // 기호 하나(공유면 둘)만 들어가는 좁은 고정 폭. 머리글에 정렬 표시 자리를 두지 않는다.
            status.minWidth = Self.statusWidth
            status.maxWidth = Self.statusWidth
            status.resizingMask = []
            (status.headerCell as? ThemedHeaderCell)?.reservesSortIndicator = false
        }
        addColumn(Column.date, L("수정한 날짜"), width: 160, sortKey: .dateModified)
        addColumn(Column.type, L("유형"), width: 150, sortKey: .type)
        addColumn(Column.size, L("크기"), width: 100, sortKey: .size)
        addColumn(Column.folder, L("폴더"), width: 300, sortKey: nil)
        // By identifier: a restored layout can put any column last.
        for hidden in [Column.folder, Column.status] {
            tableView.tableColumns.first { $0.identifier == hidden }?.isHidden = true
        }
        tableView.autosaveName = "ExplorerDetailsColumns"
        tableView.autosaveTableColumns = true
        // 예전에 76 으로 저장된 폭을 되돌린다.
        tableView.tableColumns.first { $0.identifier == Column.status }?.width = Self.statusWidth
        // 저장된 배치가 숨김 상태까지 되살린다. 상태·폴더 열은 위치에 따라 켜므로 처음에는 다시 숨긴다.
        for hidden in [Column.folder, Column.status] {
            tableView.tableColumns.first { $0.identifier == hidden }?.isHidden = true
        }

        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask(.every, forLocal: true)
        tableView.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)

        tableScroll.documentView = tableView
        tableScroll.hasVerticalScroller = true
        tableScroll.hasHorizontalScroller = true
        tableScroll.autohidesScrollers = true
        tableScroll.backgroundColor = Theme.contentBackground
        tableScroll.borderType = .noBorder

        // 이름 열이 남는 폭을 차지한다 (DESIGN 6장).
        tableScroll.contentView.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(clipFrameChanged(_:)), name: NSView.frameDidChangeNotification,
                           object: tableScroll.contentView)
        center.addObserver(self, selector: #selector(columnDidResize(_:)), name: NSTableView.columnDidResizeNotification,
                           object: tableView)
    }

    private var isFittingNameColumn = false

    /// 이름 열 폭 = 보이는 폭 - 다른 열 폭. 이름 열을 직접 넓히면 그대로 두고 가로 스크롤한다.
    static let statusWidth: CGFloat = 58

    private func fitNameColumn() {
        guard !isFittingNameColumn, let name = tableView.tableColumns.first(where: { $0.identifier == Column.name })
        else { return }
        let others = tableView.tableColumns.filter { !$0.isHidden && $0 !== name }.reduce(0) { $0 + $1.width }
        var width = max(200, (tableScroll.contentView.bounds.width - others).rounded(.down))
        // 상태 열이 있으면 이름 열을 가장 긴 이름에 맞춰 줄여 상태 기호가 이름 가까이 오게 한다.
        // 남는 폭은 Windows 탐색기처럼 오른쪽 빈 곳으로 둔다.
        if showsStatusColumn { width = min(width, max(240, nameContentWidth)) }
        guard abs(name.width - width) >= 1 else { return }
        isFittingNameColumn = true
        name.width = width
        isFittingNameColumn = false
    }

    /// 이름 열에 보이는 내용의 폭: 앞 여백 12, 아이콘 16, 간격 8, 이름, 뒤 여백 20. 항목이 많으면 앞쪽 2000개만 잰다.
    private var nameContentWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: Theme.Font.body)
        let widest = shown.prefix(2000).reduce(CGFloat(0)) { widest, item in
            max(widest, (displayName(item) as NSString).size(withAttributes: [.font: font]).width)
        }
        return (12 + 16 + 8 + widest + 20).rounded(.up)
    }

    @objc private func clipFrameChanged(_ note: Notification) { fitNameColumn() }

    @objc private func columnDidResize(_ note: Notification) {
        let column = note.userInfo?["NSTableColumn"] as? NSTableColumn
        if column?.identifier != Column.name { fitNameColumn() }
    }

    private func addColumn(_ id: NSUserInterfaceItemIdentifier, _ title: String, width: CGFloat, sortKey: SortKey?) {
        let column = NSTableColumn(identifier: id)
        column.title = title
        column.width = width
        column.minWidth = 50
        let header = ThemedHeaderCell(textCell: title)
        // 이름 열 머리글은 아래 줄의 아이콘과 왼쪽을 맞춘다.
        if id == Column.name { header.titleInset = Self.nameInset }
        column.headerCell = header
        if let sortKey {
            column.sortDescriptorPrototype = NSSortDescriptor(key: sortKey.rawValue, ascending: true)
        }
        if id == Column.size { column.headerCell.alignment = .right }
        tableView.addTableColumn(column)
    }

    private func setUpCollection() {
        collectionView.listController = self
        collectionView.collectionViewLayout = NSCollectionViewFlowLayout()
        collectionView.register(FileIconItem.self, forItemWithIdentifier: FileIconItem.identifier)
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [Theme.contentBackground]
        collectionView.registerForDraggedTypes([.fileURL])
        collectionView.setDraggingSourceOperationMask(.every, forLocal: true)
        collectionView.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        collectionView.setAccessibilityLabel(L("파일 목록"))

        collectionScroll.documentView = collectionView
        collectionScroll.hasVerticalScroller = true
        collectionScroll.autohidesScrollers = true
        collectionScroll.backgroundColor = Theme.contentBackground
        collectionScroll.borderType = .noBorder
    }

    /// 보기를 바꾼다. 선택은 바꾸기 전 보기(previous)에서 읽어 새 보기로 옮긴다 (M4).
    private func applyMode(from previous: ViewMode) {
        let selection = selectedIndexes(in: previous).filter { $0 < shown.count }.map { shown[$0].url }
        let hadFocus = containerView.window.map { isFocused(in: $0) } ?? false
        cancelRename()
        tableScroll.isHidden = mode != .details
        collectionScroll.isHidden = mode == .details
        if let layout = collectionView.collectionViewLayout as? NSCollectionViewFlowLayout {
            layout.itemSize = FileIconItem.itemSize(for: mode)
            layout.minimumInteritemSpacing = mode == .list ? 0 : 4
            layout.minimumLineSpacing = mode == .list ? 0 : 4
            layout.sectionInset = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
            layout.invalidateLayout()
        }
        // 숨은 보기는 setItems 에서 다시 그리지 않으므로 여기서 채운다. 이전 보기의 선택은 비운다.
        suppressSelectionCallback = true
        if mode == .details {
            tableView.reloadData()
            collectionView.selectionIndexPaths = []
        } else {
            collectionView.reloadData()
            tableView.deselectAll(nil)
        }
        suppressSelectionCallback = false
        select(selection, scroll: true, notify: false)
        if hadFocus { focus() }
    }

    private func isFocused(in window: NSWindow) -> Bool {
        guard let responder = window.firstResponder as? NSView else { return false }
        return responder === tableView || responder === collectionView
    }

    // MARK: 항목

    /// 다른 폴더로 옮길 때 지금 줄을 그대로 둔 채 화면을 멈춘다. 그 사이 항목을 비우고 새 폴더를 읽어도
    /// 빈 목록이 그려지지 않는다. 멈춘 동안 items·선택 항목은 새 폴더 기준(대개 빈 목록)이라 명령이 이전 폴더
    /// 항목에 가지 않고, 덮개가 누르기와 끌기를 받아 이전 줄에 손댈 수 없게 한다.
    /// 화면을 그림으로 떠 두지 않으므로 이동할 때마다 창 크기만 한 비트맵을 만들지 않는다. 그런 비트맵은
    /// 놓아도 메모리 할당기와 Core Animation 이 그 자리를 붙잡고 있어 이동을 거듭하면 사용량이 크게 불어났다.
    private var inputBlocker: ListInputBlocker?

    func freezeDisplay() {
        guard inputBlocker == nil, !containerView.isHidden, containerView.window != nil else { return }
        let blocker = ListInputBlocker()
        blocker.frame = containerView.bounds
        containerView.addSubview(blocker, positioned: .above, relativeTo: nil)
        inputBlocker = blocker
    }

    /// 멈춤을 풀고 그동안 받은 항목을 넣는다. 새 목록을 넣는 같은 차례에 부르면 그 사이 모습이 그려지지 않는다.
    func thawDisplay() {
        guard let blocker = inputBlocker else { return }
        blocker.removeFromSuperview()
        inputBlocker = nil
        if let pending {
            self.pending = nil
            show(pending.items, selecting: pending.selecting)
        }
    }

    var isDisplayFrozen: Bool { inputBlocker != nil }

    func setItems(_ newItems: [FileItem], selecting urls: [URL]) {
        if isRenaming { cancelRename() }
        if isDisplayFrozen {
            pending = (newItems, urls)
            return
        }
        show(newItems, selecting: urls)
    }

    private func show(_ newItems: [FileItem], selecting urls: [URL]) {
        shown = newItems
        suppressSelectionCallback = true
        // 보이는 보기만 다시 그린다. 숨은 보기는 보기를 바꿀 때 채우고 선택도 그때 옮긴다 (M8).
        if mode == .details { tableView.reloadData() } else { collectionView.reloadData() }
        if showsStatusColumn { fitNameColumn() }
        suppressSelectionCallback = false
        select(urls, scroll: false)
    }

    func showMessage(_ text: String?) {
        messageLabel.stringValue = text ?? ""
        messageLabel.isHidden = text == nil
        messageButton.isHidden = true
        messageAction = nil
    }

    /// 안내와 함께 단추 하나를 보인다.
    func showMessage(_ text: String, action title: String, _ handler: @escaping () -> Void) {
        showMessage(text)
        messageButton.title = title
        messageButton.setAccessibilityLabel(title)
        messageButton.invalidateIntrinsicContentSize()
        messageButton.isHidden = false
        messageAction = handler
    }

    @objc private func messageButtonPressed(_ sender: Any?) {
        messageAction?()
    }

    func displayName(_ item: FileItem) -> String {
        Formats.displayName(item, showExtensions: showExtensions)
    }

    var selectedIndexes: IndexSet { selectedIndexes(in: mode) }

    private func selectedIndexes(in mode: ViewMode) -> IndexSet {
        if mode == .details { return tableView.selectedRowIndexes }
        return IndexSet(collectionView.selectionIndexPaths.map(\.item))
    }

    var selectedItems: [FileItem] {
        selectedIndexes.filter { $0 < items.count }.map { items[$0] }
    }

    var selectedURLs: [URL] { selectedItems.map(\.url) }

    func index(of url: URL) -> Int? {
        let key = Location.key(url)
        return items.firstIndex { Location.key($0.url) == key }
    }

    func select(_ urls: [URL], scroll: Bool = true, notify: Bool = true) {
        let keys = Set(urls.map(Location.key))
        let indexes = IndexSet(items.indices.filter { keys.contains(Location.key(items[$0].url)) })
        select(indexes: indexes, scroll: scroll, notify: notify)
    }

    func select(indexes: IndexSet, scroll: Bool = true, notify: Bool = true) {
        // 선택은 보이는 보기에만 둔다. 보기를 바꿀 때 applyMode 가 옮긴다.
        suppressSelectionCallback = true
        if mode == .details {
            tableView.selectRowIndexes(indexes, byExtendingSelection: false)
        } else {
            collectionView.selectionIndexPaths = Set(indexes.map { IndexPath(item: $0, section: 0) })
        }
        suppressSelectionCallback = false
        if scroll, let first = indexes.first {
            if mode == .details {
                tableView.scrollRowToVisible(first)
            } else {
                collectionView.scrollToItems(at: [IndexPath(item: first, section: 0)], scrollPosition: .nearestHorizontalEdge)
            }
        }
        if notify { delegate?.fileListSelectionDidChange() }
    }

    func invertSelection() {
        let current = selectedIndexes
        select(indexes: IndexSet(items.indices.filter { !current.contains($0) }), scroll: false)
    }

    func focus() {
        containerView.window?.makeFirstResponder(activeView)
    }

    func updateSortIndicator(_ order: ExplorerCore.SortOrder) {
        suppressSortCallback = true
        tableView.sortDescriptors = [NSSortDescriptor(key: order.key.rawValue, ascending: order.ascending)]
        suppressSortCallback = false
    }

    /// 잘라내기·숨김 상태에 따른 흐림(V8)만 다시 칠한다. 선택은 그대로 둔다.
    func refreshItemAppearance() {
        tableView.enumerateAvailableRowViews { rowView, row in
            guard row < self.shown.count else { return }
            let alpha = itemAlpha(self.shown[row])
            for column in 0..<rowView.numberOfColumns {
                (rowView.view(atColumn: column) as? NSView)?.alphaValue = alpha
            }
        }
        for indexPath in collectionView.indexPathsForVisibleItems() where indexPath.item < shown.count {
            collectionView.item(at: indexPath)?.view.alphaValue = itemAlpha(shown[indexPath.item])
        }
    }

    // MARK: 스크롤 위치

    /// 보이는 보기의 스크롤 위치. 풀어 놓은 탭을 되살릴 때 쓴다.
    var scrollOrigin: NSPoint {
        (mode == .details ? tableScroll : collectionScroll).contentView.bounds.origin
    }

    func scroll(to origin: NSPoint) {
        let scroll = mode == .details ? tableScroll : collectionScroll
        scroll.documentView?.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    // MARK: 클라우드 동기화 상태

    /// 보이는 항목을 앞에 둔 URL. 큰 폴더에서 화면에 있는 상태부터 채운다.
    var urlsVisibleFirst: [URL] {
        let visible: [Int]
        if mode == .details {
            let range = tableView.rows(in: tableView.visibleRect)
            visible = Array(range.location..<range.location + range.length)
        } else {
            visible = collectionView.indexPathsForVisibleItems().map(\.item).sorted()
        }
        let first = visible.filter { $0 < shown.count }
        let firstSet = Set(first)
        return first.map { shown[$0].url } + shown.indices.filter { !firstSet.contains($0) }.map { shown[$0].url }
    }

    func clearCloudStatuses() {
        guard !cloudStatuses.isEmpty else { return }
        cloudStatuses = [:]
        refreshCloudStatusCells(nil)
    }

    /// 목록에서 사라진 항목의 상태를 버린다. 남은 항목은 새 값이 올 때까지 이전 아이콘을 유지한다(깜박임 방지).
    func retainCloudStatuses(for urls: Set<URL>) {
        cloudStatuses = cloudStatuses.filter { urls.contains($0.key) }
    }

    func applyCloudStatus(_ batch: CloudStatusBatch) {
        var changed = Set<URL>()
        for url in batch.checked where cloudStatuses[url] != batch.statuses[url] {
            cloudStatuses[url] = batch.statuses[url]
            changed.insert(url)
        }
        if !changed.isEmpty { refreshCloudStatusCells(changed) }
    }

    /// 보이는 셀만 고친다. 선택과 스크롤은 그대로다. urls 가 nil 이면 보이는 셀 모두.
    private func refreshCloudStatusCells(_ urls: Set<URL>?) {
        if let column = tableView.tableColumns.firstIndex(where: { $0.identifier == Column.status }) {
            tableView.enumerateAvailableRowViews { rowView, row in
                guard row < self.shown.count, urls?.contains(self.shown[row].url) ?? true else { return }
                (rowView.view(atColumn: column) as? CloudStatusCellView)?.configure(self.cloudStatuses[self.shown[row].url])
            }
        }
        for indexPath in collectionView.indexPathsForVisibleItems() where indexPath.item < shown.count {
            let url = shown[indexPath.item].url
            guard urls?.contains(url) ?? true else { continue }
            (collectionView.item(at: indexPath) as? FileIconItem)?.setCloudStatus(cloudStatuses[url])
        }
    }

    // MARK: 이름 바꾸기 (F3)

    func beginRename(_ url: URL) {
        guard let index = index(of: url) else { return }
        cancelRename()
        select(indexes: [index], scroll: true)
        let field: NSTextField?
        if mode == .details {
            let column = tableView.column(withIdentifier: Column.name)
            field = (tableView.view(atColumn: column, row: index, makeIfNecessary: true) as? NSTableCellView)?.textField
        } else {
            collectionView.layoutSubtreeIfNeeded()
            field = (collectionView.item(at: IndexPath(item: index, section: 0)) as? FileIconItem)?.textField
        }
        guard let field else { return }
        let item = items[index]
        let editor = RenameEditor(field: field, item: item, showExtensions: showExtensions)
        editor.onCommit = { [weak self] newName in self?.delegate?.fileListRename(item, to: newName) }
        editor.onEnd = { [weak self] in
            self?.activeRename = nil
            self?.focus()
        }
        activeRename = editor
        editor.begin()
    }

    func cancelRename() {
        activeRename?.cancel()
        activeRename = nil
    }

    // MARK: 입력 (FileTableView, FileCollectionView 에서 부른다)

    func handleKey(_ event: NSEvent) -> Bool {
        delegate?.fileListHandleKey(event) ?? false
    }

    func contextMenu(at index: Int?) -> NSMenu? {
        if let index, index < items.count {
            if !selectedIndexes.contains(index) { select(indexes: [index], scroll: false) }
            return delegate?.fileListMenu(for: selectedItems)
        }
        select(indexes: [], scroll: false)
        return delegate?.fileListMenu(for: [])
    }

    func open(index: Int, inNewTab: Bool) {
        guard index >= 0, index < items.count else { return }
        let item = items[index]
        if inNewTab {
            guard item.isNavigable else { return }
            delegate?.fileListOpen([item], inNewTab: true)
        } else {
            let selection = selectedIndexes.contains(index) ? selectedItems : [item]
            delegate?.fileListOpen(selection, inNewTab: false)
        }
    }

    /// V9 아이콘 보기의 타이핑 이동. 표시 이름이 입력으로 시작하는 첫 항목을 고른다.
    func typeSelect(_ prefix: String) -> Bool {
        guard let index = items.firstIndex(where: { displayName($0).lowercased().hasPrefix(prefix.lowercased()) })
        else { return false }
        select(indexes: [index], scroll: true)
        return true
    }

    @objc private func tableDoubleClicked(_ sender: Any?) {
        let row = tableView.clickedRow
        if row >= 0 { open(index: row, inNewTab: false) }
    }

    fileprivate func selectionChangedByUser() {
        guard !suppressSelectionCallback else { return }
        delegate?.fileListSelectionDidChange()
    }
}

// MARK: - 자세히 보기

extension FileListController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < shown.count else { return nil }
        let item = shown[row]
        let id = column.identifier
        if id == Column.status {
            let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? CloudStatusCellView) ?? {
                let cell = CloudStatusCellView()
                cell.identifier = id
                return cell
            }()
            cell.configure(cloudStatuses[item.url])
            cell.alphaValue = itemAlpha(item)
            return cell
        }
        let cell = (tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView) ?? makeCell(id)
        guard let text = cell.textField else { return cell }
        switch id {
        case Column.name:
            text.stringValue = displayName(item)
            cell.imageView?.image = IconCache.shared.icon(for: item.url, side: 16)
        case Column.date:
            text.stringValue = Formats.dateString(item.dateModified)
        case Column.type:
            text.stringValue = item.typeDescription
        case Column.size:
            text.stringValue = item.isNavigable ? "" : item.size.map(Formats.humanSize) ?? ""
        case Column.folder:
            text.stringValue = Formats.folderPath(item.url)
            text.toolTip = item.url.deletingLastPathComponent().path
        default:
            break
        }
        cell.alphaValue = itemAlpha(item)
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let text = NSTextField(labelWithString: "")
        text.translatesAutoresizingMaskIntoConstraints = false
        text.lineBreakMode = .byTruncatingTail
        text.cell?.truncatesLastVisibleLine = true
        cell.addSubview(text)
        cell.textField = text
        var leading = cell.leadingAnchor
        if id == Column.name {
            text.font = .systemFont(ofSize: Theme.Font.body)
            text.textColor = Theme.primaryText
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.imageScaling = .scaleProportionallyUpOrDown
            cell.addSubview(image)
            cell.imageView = image
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.nameInset),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
            ])
            leading = image.trailingAnchor
        } else {
            // 날짜·유형·크기·폴더는 secondaryText (DESIGN 4장).
            text.font = .systemFont(ofSize: Theme.Font.secondary)
            text.textColor = Theme.secondaryText
        }
        if id == Column.size {
            text.alignment = .right
            // 숫자 폭을 같게 해 오른쪽 정렬한 크기의 자릿수가 줄을 맞춘다.
            text.font = .monospacedDigitSystemFont(ofSize: Theme.Font.secondary, weight: .regular)
        }
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leading, constant: id == Column.name ? 8 : 10),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: id == Column.size ? -Theme.Space.l : -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = ThemedRowView()
        view.horizontalInset = Self.rowInset
        view.isHovered = row == self.tableView.hoveredRow
        return view
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        selectionChangedByUser()
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !suppressSortCallback, let descriptor = tableView.sortDescriptors.first,
              let key = SortKey(rawValue: descriptor.key ?? "") else { return }
        delegate?.fileListSortDidChange(ExplorerCore.SortOrder(key: key, ascending: descriptor.ascending))
    }

    /// V9 타이핑 이동은 NSTableView 기본 기능에 표시 이름을 넘긴다.
    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        guard tableColumn?.identifier == Column.name, row < shown.count else { return nil }
        return displayName(shown[row])
    }
}

// MARK: - 아이콘 보기

extension FileListController: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        shown.count
    }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let view = collectionView.makeItem(withIdentifier: FileIconItem.identifier, for: indexPath)
        if let cell = view as? FileIconItem, indexPath.item < shown.count {
            let item = shown[indexPath.item]
            cell.configure(name: displayName(item), icon: IconCache.shared.icon(for: item.url, side: FileIconItem.iconSide(for: mode)),
                           mode: mode, alpha: itemAlpha(item), cloudStatus: cloudStatuses[item.url])
        }
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        selectionChangedByUser()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        selectionChangedByUser()
    }
}

/// 폴더를 옮기는 동안 이전 줄 위에 덮는 투명한 막. 마우스를 모두 받아 아래 목록에 닿지 않게 한다.
@MainActor
final class ListInputBlocker: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    override func menu(for event: NSEvent) -> NSMenu? { nil }
}
