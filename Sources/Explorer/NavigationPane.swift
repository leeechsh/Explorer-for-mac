import AppKit
import ExplorerCore
import IOKit.ps

/// 탐색 창 항목.
@MainActor
final class NavNode: NSObject {
    enum Kind { case home, header, folder, pinned, thisMac, volume, cloud, trash }
    let kind: Kind
    let title: String
    let url: URL?
    let volume: VolumeInfo?
    /// 클라우드 위치일 때 iCloud Drive 인지. 아이콘을 고르는 데 쓴다.
    var isICloud = false
    /// nil 이면 아직 하위 폴더를 읽지 않았다.
    var children: [NavNode]?
    /// 백그라운드에서 하위 폴더를 읽는 중.
    var isLoading = false
    /// 읽는 중에 다시 읽기 요청이 왔다. 끝나면 한 번 더 읽는다.
    var needsReload = false

    init(_ kind: Kind, title: String, url: URL?, volume: VolumeInfo? = nil, children: [NavNode]? = nil) {
        self.kind = kind
        self.title = title
        self.url = url
        self.volume = volume
        self.children = children
    }

    /// 머리글과 휴지통은 펼치지 않는다. 내 Mac 은 볼륨을, 나머지는 폴더 트리를 펼친다.
    var isExpandable: Bool { readsChildren || kind == .thisMac }

    /// 읽어 둔 하위 폴더. 아직 읽지 않았으면 빈 배열이다.
    var loadedChildren: [NavNode] { children ?? [] }

    /// 폴더 트리 펼치기. 느린 볼륨에서도 화면이 멈추지 않도록 백그라운드에서 읽고 끝나면 completion 을 부른다.
    /// 숨김 폴더는 트리에 넣지 않는다.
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

    /// 빠른 액세스·위치처럼 섹션 머리글로 그리는 노드. 펼치거나 고를 수 없는 이름표다.
    var isSectionHeader: Bool { kind == .header }

    /// 트리 노드 중 하위 폴더를 디스크에서 읽어 채우는 종류.
    var readsChildren: Bool { [.home, .folder, .pinned, .volume, .cloud].contains(kind) }

    /// 다시 만들 때 같은 항목을 알아보는 열쇠.
    var identity: String { "\(kind)|" + (url.map(Location.key) ?? title) }
}

/// N6 탐색 창: 홈, 빠른 액세스 (고정 폴더), 위치 (내 Mac, 볼륨, 네트워크, 클라우드), 휴지통.
/// Finder 사이드바처럼 머리글 아래 항목을 한 단계 목록으로 나란히 놓는다. 머리글은 접지 않는다.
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
    private let quickAccess = NavNode(.header, title: L("빠른 액세스"), url: nil)
    private let locations = NavNode(.header, title: L("위치"), url: nil)
    private var suppressSelection = false
    /// 마지막으로 select(url:) 로 고른 위치. 트리를 다시 그린 뒤 선택을 되살릴 때 쓴다.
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
        // 열은 탐색 창 폭을 그대로 채운다. 자동 맞춤을 켜면 항목을 다시 읽을 때 열이 좁아져 이름이 잘린다.
        outline.autoresizesOutlineColumn = false
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        column.resizingMask = .autoresizingMask
        outline.dataSource = self
        outline.delegate = self
        outline.pane = self
        outline.registerForDraggedTypes([.fileURL])
        outline.setAccessibilityLabel(L("탐색 창"))
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        // 첫 항목(홈)이 명령 모음 구분선에 붙지 않도록 위에 12 를 둔다. 자동 조정을 끄지 않으면 이 값이 무시된다.
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: Theme.Space.m, left: 0, bottom: Theme.Space.s, right: 0)
        // 탐색 창은 반투명 재질 (DESIGN 4장).
        UI.pin(background, to: self)
        UI.pin(scroll, to: self)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: 데이터

    func reloadAll() { rebuild() }
    func reloadPins() { rebuild() }
    func reloadVolumes() { rebuild() }

    /// 맨 위 목록을 다시 만든다. 같은 항목은 읽어 둔 하위 폴더와 펼침 상태를 이어받는다.
    private func rebuild() {
        // 맨 위 항목과 내 Mac 아래 볼륨은 새로 만들므로 identity 로, 그 아래 폴더는 같은 객체로 펼침을 되살린다.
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
        var nodes = [NavNode(.home, title: L("홈"), url: Location.home), quickAccess]
        nodes += AppState.shared.pins.folders.map {
            NavNode(.pinned, title: FileManager.default.displayName(atPath: $0.path), url: $0)
        }
        nodes.append(locations)
        // 볼륨은 Finder 의 컴퓨터처럼 내 Mac 아래 한 단계 들여 놓는다. 처음에는 펼쳐 둔다.
        let thisMac = NavNode(.thisMac, title: L("내 Mac"), url: Location.thisMac)
        thisMac.children = VolumeLister.volumes().map { NavNode(.volume, title: $0.name, url: $0.url, volume: $0) }
        if isFirstBuild { expandedIdentities.insert(thisMac.identity) }
        nodes.append(thisMac)
        nodes += CloudDriveLister.drives().map { drive in
            let node = NavNode(.cloud, title: drive.name, url: drive.url)
            node.isICloud = drive.isICloud
            return node
        }
        if let trash = Location.trash { nodes.append(NavNode(.trash, title: L("휴지통"), url: trash)) }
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

    /// 맨 위 목록에서 고정 항목이 차지하는 자리.
    private var pinRange: Range<Int> {
        guard let header = roots.firstIndex(where: { $0 === quickAccess }) else { return 0..<0 }
        let start = header + 1
        return start..<(roots[start...].firstIndex { $0.kind != .pinned } ?? roots.count)
    }

    /// 이미 읽어 둔 노드의 하위 폴더를 다시 읽는다. folders 가 nil 이면 읽어 둔 노드 전부다.
    /// 만들기·삭제·이름 바꾸기 뒤나 F5 에 부른다. 펼침 상태와 하위 노드는 경로가 같으면 그대로 둔다 (M7).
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
            // 하위 폴더가 그대로면(파일만 바뀌었으면) 다시 그리지 않는다. 다시 넣으면 펼침이 접혔다 펴지며 깜박인다.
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

    /// 현재 위치와 같은 항목을 고른다. 펼쳐진 항목만 찾는다.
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

    /// 펼칠 때 처음이면 하위 폴더를 백그라운드에서 읽고, 다 읽으면 그 항목만 다시 그린다.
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
            // 빠른 액세스 고정 표시. 흐리게, 마우스를 올린 행에서만 보인다 (DESIGN 4·6장).
            let pin = NSImageView(image: Theme.symbol("pin.fill", L("고정됨"), size: 10))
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

    /// 빠른 액세스·위치 섹션 머리글: 11pt 회색 굵은 글자 (DESIGN 6장).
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

    /// 떠난 행의 꺾쇠를 떼어 NavOutlineView 가 다시 쓰게 한다. 행은 한동안 남아 있어 그대로 두면 새로 만든다.
    func outlineView(_ outlineView: NSOutlineView, didRemove rowView: NSTableRowView, forRow row: Int) {
        for view in rowView.subviews where view.identifier == NSOutlineView.disclosureButtonIdentifier {
            view.removeFromSuperview()
        }
    }

    /// 모든 행이 같은 모양의 SF Symbol 을 accent 한 색, 같은 크기로 쓴다 (Finder 사이드바와 같은 시각 언어).
    private func icon(for node: NavNode) -> NSImage {
        NavIcon.image(NavIcon.symbol(for: node), node.title)
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        guard let node = item as? NavNode else { return Theme.Metric.rowHeight }
        if let volume = node.volume, volume.totalBytes > 0 { return 38 }
        // 머리글 위에 간격 12 를 더 둔다.
        return node.isSectionHeader ? Theme.Metric.rowHeight + Theme.Space.m : Theme.Metric.rowHeight
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? NavNode)?.isSectionHeader == false
    }

    // MARK: 마우스를 올린 행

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

    // MARK: 끌기

    /// 고정 항목만 끌 수 있다. 빠른 액세스 안에서 순서를 바꾸는 용도다.
    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let node = item as? NavNode, node.kind == .pinned, let url = node.url else { return nil }
        return url as NSURL
    }

    // MARK: 놓기 (F10)

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        // 탐색 창에서 끈 고정 항목은 빠른 액세스 안에서 순서만 바꾼다. 실제 폴더를 옮기거나 버리지 않는다.
        // 다른 창의 탐색 창에서 끈 것도 같다. 고정 목록은 모든 창이 함께 쓴다.
        let fromPane = info.draggingSource is NavOutlineView
        // 빠른 액세스 머리글이나 고정 항목 사이에 폴더를 놓으면 고정한다 (Windows 와 같음).
        if let position = pinPosition(item as? NavNode, index: index, fromPane: fromPane) {
            guard !Self.folders(in: info).isEmpty else { return [] }
            outlineView.setDropItem(nil, dropChildIndex: pinRange.lowerBound + position)
            return .link
        }
        guard !fromPane, let node = item as? NavNode, index == NSOutlineViewDropOnItemIndex,
              let url = node.url, !Location.isThisMac(url) else { return [] }
        if node.kind == .trash {
            // 끄는 쪽이 이동을 허용할 때만 휴지통으로 보낸다.
            let mask = info.draggingSourceOperationMask
            return mask.contains(.move) || mask.contains(.generic) ? .move : []
        }
        return DragPolicy.operation(for: info, urls: DragPolicy.fileURLs(from: info.draggingPasteboard), destination: url)
    }

    /// 놓으면 고정할 자리 (고정 목록 안의 순번). 고정과 상관없는 곳이면 nil.
    /// 머리글 위는 맨 끝, 고정 항목 사이는 그 자리. 탐색 창에서 끈 것을 고정 항목 위에 놓으면 그 앞이다.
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

    /// 끌어 온 항목 중 열 수 있는 폴더. 패키지(.app)와 파일은 고정하지 않는다.
    private static func folders(in info: NSDraggingInfo) -> [URL] {
        DragPolicy.fileURLs(from: info.draggingPasteboard).filter { (try? FileItem.load($0))?.isNavigable == true }
    }

    // MARK: 우클릭, 가운데 클릭 (N7, N8)

    func menu(forRow row: Int) -> NSMenu? {
        guard row >= 0, let node = outline.item(atRow: row) as? NavNode, let url = node.url,
              !Location.isThisMac(url) else { return nil }
        let menu = NSMenu()
        addItem(menu, L("열기"), #selector(openItem(_:)), url)
        addItem(menu, L("새 탭에서 열기"), #selector(openItemInNewTab(_:)), url)
        if node.kind != .trash {
            menu.addItem(.separator())
            let pinned = AppState.shared.pins.isPinned(url)
            addItem(menu, pinned ? L("빠른 액세스에서 고정 해제") : L("빠른 액세스에 고정"), #selector(togglePin(_:)), url)
            menu.addItem(.separator())
            addItem(menu, L("속성"), #selector(showProperties(_:)), url)
        }
        if node.volume?.isEjectable == true {
            menu.addItem(.separator())
            addItem(menu, L("꺼내기"), #selector(eject(_:)), url)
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

    /// 외장 디스크, 디스크 이미지, 네트워크 공유를 꺼낸다. 끝나면 볼륨 알림이 목록을 다시 만든다.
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

    /// 고정 항목 끌기는 순서 바꾸기 전용이다. 앱 밖이나 파일 목록에서 실제 폴더 이동, 복사가 되지 않게 연결만 허용한다.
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

    /// 선택 막대가 펼침 꺾쇠와 겹치지 않도록 내용을 오른쪽으로 민다.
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

    /// 펼침 꺾쇠는 마우스가 탐색 창 위에 있을 때만 보인다. 펼친 상태는 그대로다 (DESIGN 6장).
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

    /// 이 트리가 만든 펼침 꺾쇠. macOS 27 의 NSOutlineView 는 다시 읽을 때마다 꺾쇠 몇 개를 재사용하지 않고 버리는데,
    /// 버린 꺾쇠를 NSView 알림 관찰 블록이 계속 붙잡아 풀리지 않는다. 창을 닫아도 남아 하룻밤에 1600 개, 25 MB 가 쌓였다.
    /// 그래서 꺾쇠는 직접 모아 두고, 행에서 떨어진 것을 다시 쓴다.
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

/// 볼륨 행: 아이콘, 이름, 용량 막대.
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

/// 드라이브 용량 막대. accent 로 칠하고 사용률 90% 이상이면 빨간색 (DESIGN 2장 driveBar).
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
        L("%1$@ 중 %2$@ 사용 가능", Formats.humanSize(volume.totalBytes), Formats.humanSize(volume.availableBytes))
    }
}

/// 탐색 창 아이콘: 윤곽선 SF Symbol, 13pt, accent 한 색.
@MainActor
enum NavIcon {
    static func image(_ name: String, _ label: String) -> NSImage {
        let image = Theme.symbol(name, label, size: 13)
        // 단색으로 그린다. 여러 층 기호(노트북 화면 등)가 면으로 채워져 무거워 보이지 않게 한다.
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

    /// 표준 폴더는 저마다의 기호, 나머지는 폴더.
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

    /// 배터리가 있으면 노트북 기호.
    static let computer: String = {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = info.flatMap { IOPSCopyPowerSourcesList($0)?.takeRetainedValue() as? [CFTypeRef] } ?? []
        return list.isEmpty ? "desktopcomputer" : "laptopcomputer"
    }()
}
