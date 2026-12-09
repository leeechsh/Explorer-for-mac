import AppKit
import ExplorerCore
import IOKit.ps

/// Navigation pane item.
@MainActor
final class NavNode: NSObject {
    enum Kind { case home, header, folder, pinned, thisMac, volume, cloud, trash }
    let kind: Kind
    let title: String
    let url: URL?
    let volume: VolumeInfo?
    /// For a cloud location, whether it is iCloud Drive. Used to pick the icon.
    var isICloud = false
    /// nil means the subfolders have not been read yet.
    var children: [NavNode]?
    /// Reading subfolders in the background.
    var isLoading = false
    /// Another read was requested while reading. Read once more when done.
    var needsReload = false

    init(_ kind: Kind, title: String, url: URL?, volume: VolumeInfo? = nil, children: [NavNode]? = nil) {
        self.kind = kind
        self.title = title
        self.url = url
        self.volume = volume
        self.children = children
    }

    /// Headers and the Trash don't expand. This Mac expands to volumes; the rest expand to folder trees.
    var isExpandable: Bool { readsChildren || kind == .thisMac }

    /// Subfolders read so far. An empty array if not read yet.
    var loadedChildren: [NavNode] { children ?? [] }

    /// Expanding the folder tree. Reads in the background so slow volumes never freeze the view, then calls completion.
    /// Hidden folders are left out of the tree.
    func loadChildrenInBackground(_ completion: @escaping @MainActor (NavNode) -> Void) {
        guard children == nil, !isLoading, let url else { return }
        isLoading = true
        Task { [weak self] in
            let folders = await Task.detached(priority: .userInitiated) { Self.readFolders(url) }.value
            guard let self else { return }
            self.isLoading = false
            self.children = folders.map { NavNode(.folder, title: $0.name, url: $0.url) }
            completion(self)
        }
    }
}

extension NavNode {
    nonisolated static func readFolders(_ url: URL) -> [FileItem] {
        let items = ((try? DirectoryLister.contents(of: url, showHidden: false)) ?? []).filter(\.isNavigable)
        return FileSorter.sorted(items, by: ExplorerCore.SortOrder())
    }

    /// Nodes drawn as section headers, such as Quick access and Locations. Labels that cannot be expanded or selected.
    var isSectionHeader: Bool { kind == .header }

    /// Tree node kinds whose subfolders are read from disk.
    var readsChildren: Bool { [.home, .folder, .pinned, .volume, .cloud].contains(kind) }

    /// Key that recognizes the same item when rebuilding.
    var identity: String { "\(kind)|" + (url.map(Location.key) ?? title) }
}

/// N6 navigation pane: Home, Quick access (pinned folders), Locations (This Mac, volumes, network, cloud), Trash.
/// Like the Finder sidebar, items sit side by side in a single-level list under each header. Headers don't collapse.
@MainActor
final class NavigationPane: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onNavigate: ((URL) -> Void)?
    var onOpenInNewTab: ((URL) -> Void)?
    var onDrop: (([URL], URL, NSDragOperation) -> Bool)?
    var onProperties: ((URL) -> Void)?
    var onTrash: (([URL]) -> Void)?

    private let outline = NavOutlineView()
    private let scroll = OverlayScrollView()
    private let background = MicaView()
    private var roots: [NavNode] = []
    private let quickAccess = NavNode(.header, title: L("Quick access"), url: nil)
    private let locations = NavNode(.header, title: L("Locations"), url: nil)
    private var suppressSelection = false
    /// Location last chosen with select(url:). Used to restore the selection after the tree redraws.
    private var selectedURL: URL?

    override init(frame: NSRect) {
        super.init(frame: frame)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("nav"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = .clear
        outline.selectionHighlightStyle = .regular
        outline.intercellSpacing = NSSize(width: 0, height: 0)
        outline.floatsGroupRows = false
        outline.indentationPerLevel = Theme.Metric.navIndent
        // The column fills the navigation pane width. With autosizing on, the column narrows when items are reread and names get cut off.
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        column.resizingMask = .autoresizingMask
        outline.dataSource = self
        outline.delegate = self
        outline.pane = self
        outline.registerForDraggedTypes([.fileURL])
        outline.setAccessibilityLabel(L("Navigation pane"))
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        // Leave 12 on top so the first item (Home) does not touch the command bar divider. Without turning off automatic adjustment this value is ignored.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: Theme.Space.m, left: 0, bottom: Theme.Space.s, right: 0)
        // The navigation pane uses a translucent material (DESIGN §4).
        UI.pin(background, to: self)
        UI.pin(scroll, to: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Data

    func reloadAll() { rebuild() }
    func reloadPins() { rebuild() }
    func reloadVolumes() { rebuild() }

    /// Rebuilds the top-level list. Items that stay keep their loaded subfolders and expanded state.
    private func rebuild() {
        // Top-level items and the volumes under This Mac are rebuilt, so their expansion is restored by identity; folders below by the same object.
        let isFirstBuild = roots.isEmpty
        var previous: [String: NavNode] = [:]
        var expandedIdentities = Set<String>()
        var expanded = Set<ObjectIdentifier>()
        for node in roots {
            previous[node.identity] = node
            if node.kind == .thisMac { for volume in node.loadedChildren { previous[volume.identity] = volume } }
        }
        for row in 0..<outline.numberOfRows {
            guard let node = outline.item(atRow: row) as? NavNode, outline.isItemExpanded(node) else { continue }
            if previous[node.identity] === node { expandedIdentities.insert(node.identity) } else { expanded.insert(ObjectIdentifier(node)) }
        }
        var nodes = [NavNode(.home, title: L("Home"), url: Location.home), quickAccess]
        // Folders pinned on a network share use their plain name: asking for the display name waits on the server.
        nodes += AppState.shared.pins.folders.map {
            let title = VolumeLister.isOnRemoteVolume($0) ? $0.lastPathComponent : FileManager.default.displayName(atPath: $0.path)
            return NavNode(.pinned, title: title, url: $0)
        }
        nodes.append(locations)
        // Volumes sit one level in under This Mac, like Finder's Computer. Expanded at first.
        let thisMac = NavNode(.thisMac, title: L("This Mac"), url: Location.thisMac)
        thisMac.children = VolumeLister.volumes().map { NavNode(.volume, title: $0.name, url: $0.url, volume: $0) }
        if isFirstBuild { expandedIdentities.insert(thisMac.identity) }
        nodes.append(thisMac)
        nodes += CloudDriveLister.drives().map { drive in
            let node = NavNode(.cloud, title: drive.name, url: drive.url)
            node.isICloud = drive.isICloud
            return node
        }
        if let trash = Location.trash { nodes.append(NavNode(.trash, title: L("Trash"), url: trash)) }
        for node in nodes + thisMac.loadedChildren where node.readsChildren {
            node.children = previous[node.identity]?.children
        }
        roots = nodes
        outline.reloadData()
        func restore(_ node: NavNode) {
            outline.expandItem(node)
            for child in node.loadedChildren
            where expanded.contains(ObjectIdentifier(child)) || expandedIdentities.contains(child.identity) {
                if !child.loadedChildren.isEmpty { restore(child) }
            }
        }
        for node in roots where expandedIdentities.contains(node.identity) && !node.loadedChildren.isEmpty { restore(node) }
        outline.sizeLastColumnToFit()
        if let selectedURL { select(url: selectedURL) }
    }

    /// Range of the pinned items in the top-level list.
    private var pinRange: Range<Int> {
        guard let header = roots.firstIndex(where: { $0 === quickAccess }) else { return 0..<0 }
        let start = header + 1
        return start..<(roots[start...].firstIndex { $0.kind != .pinned } ?? roots.count)
    }

    /// Rereads the subfolders of nodes already read. With folders nil, every node read so far.
    /// Called after create, delete or rename, and on F5. Expanded state and child nodes stay when the path is the same (M7).
    func refreshTree(_ folders: [URL]?) {
        let keys = folders.map { Set($0.map(Location.key)) }
        var stack = roots
        while let node = stack.popLast() {
            stack += node.loadedChildren
            guard node.readsChildren, node.children != nil, let url = node.url else { continue }
            if let keys, !keys.contains(Location.key(url)) { continue }
            reloadChildren(of: node)
        }
    }

    private func reloadChildren(of node: NavNode) {
        guard let url = node.url else { return }
        if node.isLoading { node.needsReload = true; return }
        node.isLoading = true
        Task { [weak self, weak node] in
            let folders = await Task.detached(priority: .userInitiated) { NavNode.readFolders(url) }.value
            guard let self, let node else { return }
            node.isLoading = false
            // If the subfolders are unchanged (only files changed), don't redraw. Reinserting collapses and re-expands the node and flickers.
            let unchanged = node.children != nil
                && node.loadedChildren.map { $0.url.map(Location.key) } == folders.map { Location.key($0.url) }
                && node.loadedChildren.map(\.title) == folders.map(\.name)
            if unchanged {
                if node.needsReload {
                    node.needsReload = false
                    self.reloadChildren(of: node)
                }
                return
            }
            let wasExpanded = self.outline.isItemExpanded(node)
            var previous: [String: NavNode] = [:]
            var expanded = Set<String>()
            for child in node.loadedChildren {
                guard let childURL = child.url else { continue }
                let key = Location.key(childURL)
                previous[key] = previous[key] ?? child
                if self.outline.isItemExpanded(child) { expanded.insert(key) }
            }
            node.children = folders.map { previous[Location.key($0.url)] ?? NavNode(.folder, title: $0.name, url: $0.url) }
            self.outline.reloadItem(node, reloadChildren: true)
            if wasExpanded, !node.loadedChildren.isEmpty {
                self.outline.expandItem(node)
                for child in node.loadedChildren where expanded.contains(Location.key(child.url!)) {
                    self.outline.expandItem(child)
                }
            }
            self.select(url: self.selectedURL ?? url)
            if node.needsReload {
                node.needsReload = false
                self.reloadChildren(of: node)
            }
        }
    }

    /// Selects the item matching the current location. Searches expanded items only.
    func select(url: URL) {
        selectedURL = url
        let key = Location.isThisMac(url) ? url.absoluteString : Location.key(url)
        var match = -1
        for row in 0..<outline.numberOfRows {
            guard let node = outline.item(atRow: row) as? NavNode, let nodeURL = node.url else { continue }
            let nodeKey = Location.isThisMac(nodeURL) ? nodeURL.absoluteString : Location.key(nodeURL)
            if nodeKey == key { match = row; break }
        }
        suppressSelection = true
        if match >= 0 {
            outline.selectRowIndexes([match], byExtendingSelection: false)
        } else {
            outline.deselectAll(nil)
        }
        suppressSelection = false
    }

    // MARK: NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? NavNode else { return roots.count }
        return node.loadedChildren.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? NavNode else { return roots[index] }
        return node.loadedChildren[index]
    }

    /// On first expansion, reads subfolders in the background and redraws only that item when done.
    func outlineViewItemWillExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? NavNode, node.children == nil else { return }
        node.loadChildrenInBackground { [weak self] node in
            guard let self else { return }
            self.outline.reloadItem(node, reloadChildren: true)
            if node.loadedChildren.isEmpty {
                self.outline.collapseItem(node)
            } else {
                self.outline.expandItem(node)
            }
            self.select(url: self.selectedURL ?? node.url ?? Location.home)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? NavNode else { return false }
        if let children = node.children, node.kind == .folder { return !children.isEmpty }
        return node.isExpandable
    }

    // MARK: NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? NavNode else { return nil }
        if let volume = node.volume, volume.totalBytes > 0 { return VolumeCellView(volume: volume, icon: icon(for: node)) }
        if node.isSectionHeader { return sectionHeaderCell(node) }
        let cell = NSTableCellView()
        let image = NSImageView(image: icon(for: node))
        image.translatesAutoresizingMaskIntoConstraints = false
        image.imageScaling = .scaleProportionallyUpOrDown
        let text = UI.label(node.title, size: Theme.Font.body)
        cell.addSubview(image)
        cell.addSubview(text)
        cell.imageView = image
        cell.textField = text
        var trailing = cell.trailingAnchor
        if node.kind == .pinned {
            // Quick access pin mark. Dimmed, shown only on the hovered row (DESIGN §4, §6).
            let pin = NSImageView(image: Theme.symbol("pin.fill", L("Pinned"), size: 10))
            pin.translatesAutoresizingMaskIntoConstraints = false
            pin.contentTintColor = Theme.secondaryText.withAlphaComponent(0.6)
            pin.identifier = Self.pinIdentifier
            pin.isHidden = true
            cell.addSubview(pin)
            NSLayoutConstraint.activate([
                pin.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -10),
                pin.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            trailing = pin.leadingAnchor
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailing, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private static let pinIdentifier = NSUserInterfaceItemIdentifier("pin")

    /// Quick access and Locations section headers: 11 pt gray bold text (DESIGN §6).
    private func sectionHeaderCell(_ node: NavNode) -> NSTableCellView {
        let cell = NSTableCellView()
        let text = UI.label(node.title, size: Theme.Font.status, color: Theme.secondaryText)
        text.font = .systemFont(ofSize: Theme.Font.status, weight: .semibold)
        cell.addSubview(text)
        cell.textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            text.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -Theme.Space.s),
        ])
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let row = ThemedRowView()
        row.showsAccentBar = true
        if (item as? NavNode)?.isSectionHeader == true { row.topInset = Theme.Space.m }
        return row
    }

    /// Detaches the disclosure button of a row that left so NavOutlineView can reuse it. Rows linger for a while, and leaving it would make a new one.
    func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int) {
        for view in rowView.subviews where view.identifier == NSOutlineView.disclosureButtonIdentifier {
            view.removeFromSuperview()
        }
    }

    /// Every row uses the same style of SF Symbol in the single accent color at the same size (the Finder sidebar's visual language).
    private func icon(for node: NavNode) -> NSImage {
        NavIcon.image(NavIcon.symbol(for: node), node.title)
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let node = item as? NavNode else { return Theme.Metric.rowHeight }
        if let volume = node.volume, volume.totalBytes > 0 { return 38 }
        // Add 12 more space above headers.
        return node.isSectionHeader ? Theme.Metric.rowHeight + Theme.Space.m : Theme.Metric.rowHeight
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? NavNode)?.isSectionHeader == false
    }

    // MARK: Hovered row

    fileprivate func setHoveredRow(_ row: Int) {
        outline.enumerateAvailableRowViews { view, index in
            let node = outline.item(atRow: index) as? NavNode
            (view as? ThemedRowView)?.isHovered = index == row && node?.isSectionHeader == false
            if node?.kind == .pinned, let cell = view.view(atColumn: 0) as? NSView {
                cell.subviews.first { $0.identifier == Self.pinIdentifier }?.isHidden = index != row
            }
        }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelection, let node = outline.item(atRow: outline.selectedRow) as? NavNode,
              let url = node.url else { return }
        onNavigate?(url)
    }

    // MARK: Dragging

    /// Only pinned items can be dragged, to reorder them within Quick access.
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let node = item as? NavNode, node.kind == .pinned, let url = node.url else { return nil }
        return url as NSURL
    }

    // MARK: Dropping (F10)

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        // A pinned item dragged from the navigation pane only reorders Quick access. It never moves or trashes the real folder.
        // The same goes for drags from another window's navigation pane. All windows share the pinned list.
        let fromPane = info.draggingSource is NavOutlineView
        // Dropping a folder on the Quick access header or between pinned items pins it (as in Windows).
        if let position = pinPosition(item as? NavNode, index: index, fromPane: fromPane) {
            guard !Self.folders(in: info).isEmpty else { return [] }
            outlineView.setDropItem(nil, dropChildIndex: pinRange.lowerBound + position)
            return .link
        }
        guard !fromPane, let node = item as? NavNode, index == NSOutlineViewDropOnItemIndex,
              let url = node.url, !Location.isThisMac(url) else { return [] }
        if node.kind == .trash {
            // Send to the Trash only if the drag source allows moving.
            let mask = info.draggingSourceOperationMask
            return mask.contains(.move) || mask.contains(.generic) ? .move : []
        }
        return DragPolicy.operation(for: info, urls: DragPolicy.fileURLs(from: info.draggingPasteboard), destination: url)
    }

    /// Position to pin at when dropped (index in the pinned list). nil where pinning does not apply.
    /// On the header, the end; between pinned items, that spot. A pane drag dropped on a pinned item goes before it.
    private func pinPosition(_ node: NavNode?, index: Int, fromPane: Bool) -> Int? {
        let range = pinRange
        if node === quickAccess { return range.count }
        if node == nil, index != NSOutlineViewDropOnItemIndex, range.lowerBound <= index, index <= range.upperBound {
            return index - range.lowerBound
        }
        if fromPane, let node, node.kind == .pinned, let row = roots.firstIndex(where: { $0 === node }) {
            return row - range.lowerBound
        }
        return nil
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo,
                     item: Any?, childIndex index: Int) -> Bool {
        if item == nil {
            let range = pinRange
            let folders = Self.folders(in: info)
            guard !folders.isEmpty, range.lowerBound <= index, index <= range.upperBound else { return false }
            AppState.shared.pin(folders, at: index - range.lowerBound)
            return true
        }
        guard let node = item as? NavNode, let url = node.url else { return false }
        let urls = DragPolicy.fileURLs(from: info.draggingPasteboard)
        if node.kind == .trash {
            guard !urls.isEmpty, let onTrash else { return false }
            onTrash(urls)
            return true
        }
        let operation = DragPolicy.operation(for: info, urls: urls, destination: url)
        guard !operation.isEmpty else { return false }
        return onDrop?(urls, url, operation) ?? false
    }

    /// Folders among the dragged items that can be opened. Packages (.app) and files are not pinned.
    private static func folders(in info: NSDraggingInfo) -> [URL] {
        DragPolicy.fileURLs(from: info.draggingPasteboard).filter { (try? FileItem.load($0))?.isNavigable == true }
    }

    // MARK: Right click and middle click (N7, N8)

    func menu(forRow row: Int) -> NSMenu? {
        guard row >= 0, let node = outline.item(atRow: row) as? NavNode, let url = node.url,
              !Location.isThisMac(url) else { return nil }
        let menu = NSMenu()
        addItem(menu, L("Open"), #selector(openItem(_:)), url)
        addItem(menu, L("Open in new tab"), #selector(openItemInNewTab(_:)), url)
        if node.kind != .trash {
            menu.addItem(.separator())
            let pinned = AppState.shared.pins.isPinned(url)
            addItem(menu, pinned ? L("Unpin from Quick access") : L("Pin to Quick access"), #selector(togglePin(_:)), url)
            menu.addItem(.separator())
            addItem(menu, L("Properties"), #selector(showProperties(_:)), url)
        }
        if node.volume?.isEjectable == true {
            menu.addItem(.separator())
            addItem(menu, L("Eject"), #selector(eject(_:)), url)
        }
        return menu
    }

    private func addItem(_ menu: NSMenu, _ title: String, _ action: Selector, _ url: URL) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = url
        menu.addItem(item)
    }

    func middleClick(row: Int) {
        guard row >= 0, let node = outline.item(atRow: row) as? NavNode, let url = node.url,
              !Location.isThisMac(url) else { return }
        onOpenInNewTab?(url)
    }

    @objc private func openItem(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { onNavigate?(url) }
    }

    @objc private func openItemInNewTab(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { onOpenInNewTab?(url) }
    }

    @objc private func togglePin(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { AppState.shared.togglePin(url) }
    }

    /// Ejects external disks, disk images and network shares. When done, the volume notification rebuilds the list.
    @objc private func eject(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        Task.detached(priority: .userInitiated) {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            } catch {
                await MainActor.run {
                    let alert = NSAlert(error: error)
                    alert.runModal()
                }
            }
        }
    }

    @objc private func showProperties(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { onProperties?(url) }
    }
}

@MainActor
final class NavOutlineView: NSOutlineView {
    weak var pane: NavigationPane?

    /// Dragging pinned items is for reordering only. Allow only link, so it never becomes a real folder move or copy outside the app or in the file list.
    override func draggingSession(_ session: NSDraggingSession,
                                  sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .link : []
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["hover"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: ["hover": true]))
    }

    /// Pushes the content right so the selection bar does not overlap the disclosure triangle.
    private static let leadingShift: CGFloat = 6

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        super.frameOfOutlineCell(atRow: row).offsetBy(dx: Self.leadingShift, dy: 0)
    }

    override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
        var frame = super.frameOfCell(atColumn: column, row: row)
        frame.origin.x += Self.leadingShift
        frame.size.width -= Self.leadingShift
        return frame
    }

    /// Disclosure triangles show only while the mouse is over the navigation pane. Expanded state stays (DESIGN §6).
    private var showsDisclosure = false {
        didSet {
            guard showsDisclosure != oldValue else { return }
            enumerateAvailableRowViews { rowView, _ in
                for view in rowView.subviews where view.identifier == NSOutlineView.disclosureButtonIdentifier {
                    view.animator().alphaValue = showsDisclosure ? 1 : 0
                }
            }
        }
    }

    /// Disclosure buttons this tree has made. On macOS 27, NSOutlineView discards a few disclosure buttons on every reload instead of reusing them,
    /// and an NSView notification observer block keeps the discarded ones alive. They outlive the window; one night piled up 1600 of them, 25 MB.
    /// So keep the buttons ourselves and reuse the ones detached from rows.
    private var disclosureButtons: [NSView] = []

    override func makeView(withIdentifier identifier: NSUserInterfaceItemIdentifier, owner: Any?) -> NSView? {
        guard identifier == NSOutlineView.disclosureButtonIdentifier else {
            return super.makeView(withIdentifier: identifier, owner: owner)
        }
        var view = disclosureButtons.first { $0.superview == nil }
        if view == nil, let made = super.makeView(withIdentifier: identifier, owner: owner) {
            if !disclosureButtons.contains(where: { $0 === made }) { disclosureButtons.append(made) }
            view = made
        }
        view?.alphaValue = showsDisclosure ? 1 : 0
        return view
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        showsDisclosure = true
        pane?.setHoveredRow(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        showsDisclosure = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        showsDisclosure = false
        pane?.setHoveredRow(-1)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        pane?.menu(forRow: row(at: convert(event.locationInWindow, from: nil)))
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            pane?.middleClick(row: row(at: convert(event.locationInWindow, from: nil)))
            return
        }
        super.otherMouseDown(with: event)
    }
}

/// Volume row: icon, name and capacity bar.
@MainActor
final class VolumeCellView: NSTableCellView {
    init(volume: VolumeInfo, icon: NSImage) {
        super.init(frame: .zero)
        let image = NSImageView(image: icon)
        image.translatesAutoresizingMaskIntoConstraints = false
        image.imageScaling = .scaleProportionallyUpOrDown
        let name = UI.label(volume.name, size: Theme.Font.body)
        let bar = CapacityBar(volume: volume)
        for view in [image, name, bar] as [NSView] { addSubview(view) }
        imageView = image
        textField = name
        toolTip = CapacityBar.caption(for: volume)
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: name.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            name.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            bar.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            bar.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 3),
            bar.heightAnchor.constraint(equalToConstant: 4),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Drive capacity bar. Painted accent; red at 90% used or more (DESIGN §2 driveBar).
@MainActor
final class CapacityBar: NSView {
    private let used: Double

    init(volume: VolumeInfo) {
        used = volume.totalBytes > 0
            ? Double(volume.totalBytes - volume.availableBytes) / Double(volume.totalBytes) : 0
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.levelIndicator)
        setAccessibilityValue(used)
        setAccessibilityLabel(Self.caption(for: volume))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        Theme.divider.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        let fill = NSRect(x: 0, y: 0, width: max(bounds.height, bounds.width * min(max(used, 0), 1)), height: bounds.height)
        Theme.driveBar(usedFraction: used).setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }

    static func caption(for volume: VolumeInfo) -> String {
        L("%2$@ free of %1$@", Formats.humanSize(volume.totalBytes), Formats.humanSize(volume.availableBytes))
    }
}

/// Navigation pane icon: outline SF Symbol, 13 pt, single accent color.
@MainActor
enum NavIcon {
    static func image(_ name: String, _ label: String) -> NSImage {
        let image = Theme.symbol(name, label, size: 13)
        // Draw in one color so multilayer symbols (a laptop screen and the like) are not filled in and heavy.
        let config = NSImage.SymbolConfiguration(paletteColors: [Theme.accent]).applying(.preferringMonochrome())
        return image.withSymbolConfiguration(config) ?? image
    }

    static func symbol(for node: NavNode) -> String {
        switch node.kind {
        case .header: return "folder"
        case .thisMac: return computer
        case .trash: return "trash"
        case .cloud: return node.isICloud ? "icloud" : "cloud"
        case .volume:
            switch node.volume?.kind ?? .internal {
            case .internal: return "internaldrive"
            case .external: return "externaldrive"
            case .optical: return "opticaldisc"
            case .network: return "network"
            }
        case .home, .pinned, .folder:
            return node.url.map(folderSymbol) ?? "folder"
        }
    }

    /// Standard folders get their own symbols; the rest get a folder.
    static func folderSymbol(_ url: URL) -> String {
        let key = Location.key(url)
        if key == Location.key(Location.home) { return "house" }
        if key == Location.key(Location.applications) { return "square.grid.2x2" }
        let map: [(FileManager.SearchPathDirectory, String)] = [
            (.desktopDirectory, "menubar.dock.rectangle"), (.documentDirectory, "doc"),
            (.downloadsDirectory, "arrow.down.circle"), (.picturesDirectory, "photo"),
            (.musicDirectory, "music.note"), (.moviesDirectory, "film"),
        ]
        for (dir, symbol) in map where Location.standard(dir).map(Location.key) == key { return symbol }
        return "folder"
    }

    /// A laptop symbol if there is a battery.
    static let computer: String = {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = info.flatMap { IOPSCopyPowerSourcesList($0)?.takeRetainedValue() as? [CFTypeRef] } ?? []
        return list.isEmpty ? "desktopcomputer" : "laptopcomputer"
    }()
}
