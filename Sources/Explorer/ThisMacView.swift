import AppKit
import ExplorerCore

/// N10 This Mac view: "Folders", "Devices and drives" and, once any are saved, "Network locations" (DESIGN §4).
@MainActor
final class ThisMacView: NSView {
    var onOpen: ((URL) -> Void)?
    private let scroll = OverlayScrollView()
    private let content = FlippedView()
    private let stack = NSStackView()
    private(set) var itemCount = 0
    private var cards: [CardView] = []
    /// Kept by URL, so the selection survives a reload when volumes or network locations change.
    private var selectedURL: URL?

    /// This Mac icon, shared by tabs, the address field and the navigation pane.
    static var computerIcon: NSImage {
        let image = Theme.symbol(NavIcon.computer, L("This Mac"), size: 13)
        return image.withSymbolConfiguration(.init(paletteColors: [Theme.accent])) ?? image
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        scroll.documentView = content
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.contentBackground
        UI.pin(scroll, to: self)
        content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload() {
        for view in stack.arrangedSubviews { view.removeFromSuperview() }
        cards = []
        let folders = Location.standardFolders
        let network = NetworkLocations.shared
        let states = network.shares.isEmpty ? [:] : network.states()
        // A connected network location shows in its own section, not again among the drives.
        let connected = Set(network.shares.filter { states[$0.id]?.isConnected == true }.map(\.mountPoint))
        let volumes = VolumeLister.volumes().filter { !connected.contains($0.url.path) }
        itemCount = folders.count + volumes.count + network.shares.count

        addSection(L("Folders (%d)", folders.count))
        addRows(folders.map { folder in
            CardView(title: folder.title, subtitle: nil, icon: IconCache.shared.icon(for: folder.url, side: 40),
                     url: folder.url, volume: nil)
        })
        stack.setCustomSpacing(18, after: stack.arrangedSubviews.last ?? stack)
        addSection(L("Devices and drives (%d)", volumes.count))
        addRows(volumes.map { volume in
            // Network volumes get their icon in the background, so a server that stopped answering can't freeze this page.
            weak var card: CardView?
            let icon = volume.kind == .network
                ? IconCache.shared.remoteIcon(for: volume.url, side: 44) { card?.setIcon($0) }
                : IconCache.shared.icon(for: volume.url, side: 44)
            let view = CardView(title: volume.name, subtitle: CapacityBar.caption(for: volume),
                                icon: icon, url: volume.url, volume: volume)
            card = view
            return view
        })
        if !network.shares.isEmpty {
            stack.setCustomSpacing(18, after: stack.arrangedSubviews.last ?? stack)
            addSection(L("Network locations (%d)", network.shares.count))
            addRows(NetworkLocationCommands.shared.cards(states: states) { [weak self] url in self?.onOpen?(url) })
        }
        let selected = cards.first { $0.url == selectedURL }
        selected?.isSelected = true
        if selected == nil { selectedURL = nil }
    }

    // MARK: Selection

    /// One card at a time is selected. A single click selects; a double click or Return opens.
    private func select(_ card: CardView?) {
        for each in cards { each.isSelected = each === card }
        selectedURL = card?.url
        window?.makeFirstResponder(self)
    }

    override var acceptsFirstResponder: Bool { true }

    /// A click on the page outside the cards clears the selection.
    override func mouseDown(with event: NSEvent) { select(nil) }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: // Return, Enter
            if let card = cards.first(where: \.isSelected) { card.open() } else { super.keyDown(with: event) }
        case 53: // Escape
            select(nil)
        default:
            super.keyDown(with: event)
        }
    }

    /// Section title with a divider running to its right.
    private func addSection(_ title: String) {
        let label = UI.label(title, size: Theme.Font.body, bold: true)
        let line = FillView(Theme.divider)
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        let header = NSStackView(views: [label, line])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10
        header.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
    }

    private func addRows(_ cards: [CardView]) {
        for card in cards where card.onOpen == nil { card.onOpen = { [weak self] url in self?.onOpen?(url) } }
        for card in cards { card.onSelect = { [weak self] in self?.select($0) } }
        self.cards += cards
        let perRow = 3
        var index = 0
        while index < cards.count {
            let row = NSStackView(views: Array(cards[index..<min(index + perRow, cards.count)]))
            row.orientation = .horizontal
            row.spacing = 8
            stack.addArrangedSubview(row)
            index += perRow
        }
    }
}

@MainActor
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Folder, drive and network location cards. hoverFill on hover; a click selects, a double click opens.
/// Drive cards show the icon, name, capacity bar and "M GB free of N GB" (DESIGN §4).
@MainActor
final class CardView: NSView {
    var onOpen: ((URL) -> Void)?
    var onSelect: ((CardView) -> Void)?
    let url: URL
    var isSelected = false {
        didSet {
            needsDisplay = true
            setAccessibilitySelected(isSelected)
        }
    }
    private let imageView: NSImageView
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { needsDisplay = true } }

    init(title: String, subtitle: String?, icon: NSImage, url: URL, volume: VolumeInfo?) {
        self.url = url
        imageView = NSImageView(image: icon)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
        toolTip = url.path

        let image = imageView
        image.translatesAutoresizingMaskIntoConstraints = false
        image.imageScaling = .scaleProportionallyUpOrDown
        let name = UI.label(title, size: Theme.Font.body)
        let column = NSStackView(views: [name])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 5
        column.translatesAutoresizingMaskIntoConstraints = false
        if let volume {
            let bar = CapacityBar(volume: volume)
            column.addArrangedSubview(bar)
            bar.widthAnchor.constraint(equalToConstant: 180).isActive = true
            bar.heightAnchor.constraint(equalToConstant: 6).isActive = true
        }
        if let subtitle {
            column.addArrangedSubview(UI.label(subtitle, size: Theme.Font.secondary, color: Theme.secondaryText))
        }
        addSubview(image)
        addSubview(column)
        let side: CGFloat = volume == nil ? 40 : 44
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: volume == nil ? 240 : 280),
            heightAnchor.constraint(equalToConstant: volume == nil ? 56 : 72),
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: side),
            image.heightAnchor.constraint(equalToConstant: side),
            column.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 12),
            column.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            column.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Replaces a placeholder icon once the real one is looked up.
    func setIcon(_ icon: NSImage) { imageView.image = icon }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor
        if isSelected { fill = isHovered ? Theme.selectionHoverFill : Theme.selectionFill }
        else if isPressed { fill = Theme.pressedFill }
        else if isHovered { fill = Theme.hoverFill }
        else { return }
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Theme.Radius.card, yRadius: Theme.Radius.card).fill()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }

    override func mouseExited(with event: NSEvent) { isHovered = false }

    func open() { onOpen?(url) }

    override func mouseDown(with event: NSEvent) {
        onSelect?(self)
        if event.clickCount == 2 { open() } else { isPressed = true }
    }

    override func mouseUp(with event: NSEvent) { isPressed = false }

    /// A right click selects the card too, so it's clear which card the menu is for.
    override func rightMouseDown(with event: NSEvent) {
        onSelect?(self)
        super.rightMouseDown(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
        open()
        return true
    }
}
