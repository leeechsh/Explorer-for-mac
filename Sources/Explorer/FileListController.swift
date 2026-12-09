import AppKit
import ExplorerCore

@MainActor
protocol FileListDelegate: AnyObject {
    func fileListOpen(_ items: [FileItem], inNewTab: Bool)
    func fileListSelectionDidChange()
    func fileListMenu(for items: [FileItem]) -> NSMenu?
    func fileListRename(_ item: FileItem, to newName: String)
    func fileListHandleKey(_ event: NSEvent) -> Bool
    /// Target folder when dropping on empty space. nil means dropping is not allowed.
    func fileListDropDestination() -> URL?
    func fileListDrop(_ urls: [URL], onto folder: URL, operation: NSDragOperation) -> Bool
    func fileListSortDidChange(_ order: ExplorerCore.SortOrder)
}

/// File list. Details view is an NSTableView (V1); the other views are an NSCollectionView (V3).
@MainActor
final class FileListController: NSObject {
    weak var delegate: FileListDelegate?

    let containerView = NSView()
    let tableView = FileTableView()
    let collectionView = FileCollectionView()
    private let tableScroll = OverlayScrollView()
    private let collectionScroll = OverlayScrollView()
    /// Empty folder and error notice.
    let messageLabel = UI.label("", color: Theme.secondaryText)
    /// Button under the notice (for example, opening Full Disk Access settings).
    private let messageButton = ThemedButton(title: "", symbol: nil, target: nil, action: nil)
    private var messageAction: (() -> Void)?

    /// Items the list shows. Table and icon view rows read these.
    private var shown: [FileItem] = []
    /// Items received while the view is frozen. The view keeps showing the old rows; these go in when the freeze ends.
    private var pending: (items: [FileItem], selecting: [URL])?
    /// Items of the current folder. While the view is frozen these are the new items not shown yet (usually an empty list).
    var items: [FileItem] { pending?.items ?? shown }
    var mode: ViewMode = .details { didSet { if oldValue != mode { applyMode(from: oldValue) } } }
    var showExtensions = true
    var showsFolderColumn = false {
        didSet { tableView.tableColumns.first { $0.identifier == Column.folder }?.isHidden = !showsFolderColumn }
    }
    /// Shown only in cloud drive folders.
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
    /// Sync statuses. Kept apart from FileItem so a status change repaints only cells, without touching sort or selection.
    private(set) var cloudStatuses: [URL: CloudStatus] = [:]

    private var activeRename: RenameEditor?
    var isRenaming: Bool { activeRename != nil }
    private var suppressSortCallback = false
    private var suppressSelectionCallback = false
    /// When the last type-to-select key was pressed.
    private var lastTypingTime: TimeInterval = 0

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
        // Empty folder notice is centered (DESIGN §4).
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

    // MARK: Setup

    /// Inset of the row highlight from both sides of the list.
    static let rowInset: CGFloat = Theme.Space.s
    /// Inset of the name column icon (and header text) from the list's left edge. 8 inside the highlight.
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
        tableView.setAccessibilityLabel(L("File list"))

        addColumn(Column.name, L("Name"), width: 320, sortKey: .name)
        addColumn(Column.status, L("Status"), width: Self.statusWidth, sortKey: nil)
        if let status = tableView.tableColumns.last {
            // Narrow fixed width for a single symbol (two when shared). No room for a sort indicator in the header.
            status.minWidth = Self.statusWidth
            status.maxWidth = Self.statusWidth
            status.resizingMask = []
            (status.headerCell as? ThemedHeaderCell)?.reservesSortIndicator = false
        }
        addColumn(Column.date, L("Date modified"), width: 160, sortKey: .dateModified)
        addColumn(Column.type, L("Type"), width: 150, sortKey: .type)
        addColumn(Column.size, L("Size"), width: 100, sortKey: .size)
        addColumn(Column.folder, L("Folder"), width: 300, sortKey: nil)
        // By identifier: a restored layout can put any column last.
        for hidden in [Column.folder, Column.status] {
            tableView.tableColumns.first { $0.identifier == hidden }?.isHidden = true
        }
        tableView.autosaveName = "ExplorerDetailsColumns"
        tableView.autosaveTableColumns = true
        // Reset widths saved as 76 in the past.
        tableView.tableColumns.first { $0.identifier == Column.status }?.width = Self.statusWidth
        // The saved layout restores hidden state too. Status and folder columns depend on the location, so hide them again at first.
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

        // The name column takes the remaining width (DESIGN §6).
        tableScroll.contentView.postsFrameChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(clipFrameChanged(_:)), name: NSView.frameDidChangeNotification,
                           object: tableScroll.contentView)
        center.addObserver(self, selector: #selector(columnDidResize(_:)), name: NSTableView.columnDidResizeNotification,
                           object: tableView)
    }

    private var isFittingNameColumn = false

    /// Name column width = visible width - other column widths. If the user widens the name column, keep it and scroll horizontally.
    static let statusWidth: CGFloat = 58

    private func fitNameColumn() {
        guard !isFittingNameColumn, let name = tableView.tableColumns.first(where: { $0.identifier == Column.name })
        else { return }
        let others = tableView.tableColumns.filter { !$0.isHidden && $0 !== name }.reduce(0) { $0 + $1.width }
        var width = max(200, (tableScroll.contentView.bounds.width - others).rounded(.down))
        // With a status column, shrink the name column to the longest name so the status symbol sits near the name.
        // Leftover width goes to empty space on the right, as in Windows Explorer.
        if showsStatusColumn { width = min(width, max(240, nameContentWidth)) }
        guard abs(name.width - width) >= 1 else { return }
        isFittingNameColumn = true
        name.width = width
        isFittingNameColumn = false
    }

    /// Width of the name column content: 12 leading, 16 icon, 8 gap, the name, 20 trailing. With many items only the first 2000 are measured.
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
        // The name column header lines up on the left with the icons in the rows below.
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
        collectionView.setAccessibilityLabel(L("File list"))

        collectionScroll.documentView = collectionView
        collectionScroll.hasVerticalScroller = true
        collectionScroll.autohidesScrollers = true
        collectionScroll.backgroundColor = Theme.contentBackground
        collectionScroll.borderType = .noBorder
    }

    /// Switches the view mode. The selection is read from the previous view and carried to the new one (M4).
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
        // setItems does not redraw hidden views, so fill it here. Clear the previous view's selection.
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

    // MARK: Items

    /// When moving to another folder, freeze the view with the current rows in place. Clearing the items and reading the new folder meanwhile
    /// never draws an empty list. While frozen, items and the selection follow the new folder (usually empty), so commands never reach
    /// the old folder's items, and a cover takes clicks and drags so the old rows cannot be touched.
    /// The view is not captured as an image, so no window-sized bitmap is made on each move. Even after release, the allocator
    /// and Core Animation held on to such bitmaps, and memory grew a lot over repeated moves.
    private var inputBlocker: ListInputBlocker?

    func freezeDisplay() {
        guard inputBlocker == nil, !containerView.isHidden, containerView.window != nil else { return }
        let blocker = ListInputBlocker()
        blocker.frame = containerView.bounds
        containerView.addSubview(blocker, positioned: .above, relativeTo: nil)
        inputBlocker = blocker
    }

    /// Ends the freeze and puts in the items received meanwhile. Called in the same pass that puts the new list in, so nothing in between is drawn.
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
        // Redraw only the visible view. Hidden views are filled, and their selection carried over, when the view mode changes (M8).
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

    /// Shows a notice with one button.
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
        // Selection lives only in the visible view. applyMode carries it over when the view mode changes.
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

    /// Repaints only the dimming for cut and hidden state (V8). The selection stays.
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

    // MARK: Scroll position

    /// Scroll position of the visible view. Used to restore a released tab.
    var scrollOrigin: NSPoint {
        (mode == .details ? tableScroll : collectionScroll).contentView.bounds.origin
    }

    func scroll(to origin: NSPoint) {
        let scroll = mode == .details ? tableScroll : collectionScroll
        scroll.documentView?.layoutSubtreeIfNeeded()
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    // MARK: Cloud sync status

    /// URLs with visible items first, so big folders fill in on-screen statuses first.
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

    /// Drops the statuses of items gone from the list. Remaining items keep their old icon until a new value arrives (no flicker).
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

    /// Updates only visible cells. Selection and scrolling stay. With urls nil, every visible cell.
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

    // MARK: Rename (F3)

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

    // MARK: Input (called from FileTableView and FileCollectionView)

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control])
        // Space while typing a name to jump to belongs to that name, as in Finder.
        if event.keyCode == 49, flags.isEmpty, event.timestamp - lastTypingTime < 1 {
            lastTypingTime = event.timestamp
            return false
        }
        if flags.isEmpty, event.keyCode != 49, let chars = event.characters, !chars.isEmpty,
           chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 }) {
            lastTypingTime = event.timestamp
        }
        return delegate?.fileListHandleKey(event) ?? false
    }

    /// The icon shown for a file, if its row or item is on screen. Quick Look zooms from it.
    func iconView(for url: URL) -> NSImageView? {
        guard let index = index(of: url) else { return nil }
        let icon: NSImageView?
        if mode == .details {
            guard let column = tableView.tableColumns.firstIndex(where: { $0.identifier == Column.name }) else { return nil }
            icon = (tableView.view(atColumn: column, row: index, makeIfNecessary: false) as? NSTableCellView)?.imageView
        } else {
            icon = collectionView.item(at: IndexPath(item: index, section: 0))?.imageView
        }
        guard let icon, let window = icon.window, !icon.isHiddenOrHasHiddenAncestor,
              activeView.visibleRect.intersects(icon.convert(icon.bounds, to: activeView)),
              window.isVisible else { return nil }
        return icon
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

    /// V9 type-to-select in icon views. Selects the first item whose display name starts with the typed text.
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

// MARK: - Details view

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
            // Date, type, size and folder use secondaryText (DESIGN §4).
            text.font = .systemFont(ofSize: Theme.Font.secondary)
            text.textColor = Theme.secondaryText
        }
        if id == Column.size {
            text.alignment = .right
            // Equal-width digits keep the right-aligned sizes lined up.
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

    /// V9 type-to-select hands display names to NSTableView's built-in feature.
    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        guard tableColumn?.identifier == Column.name, row < shown.count else { return nil }
        return displayName(shown[row])
    }
}

// MARK: - Icon views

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

/// Clear cover over the old rows while moving between folders. Takes every mouse event so none reaches the list below.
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
