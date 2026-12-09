import AppKit
import ExplorerCore

/// N4, N5 address bar. Path buttons normally, a text field in edit mode.
@MainActor
final class AddressBar: NSView, NSTextFieldDelegate {
    var onNavigate: ((URL) -> Void)?
    var onSubmit: ((String) -> Void)?
    var onEditingEnded: (() -> Void)?

    private let iconView = NSImageView()
    private let crumbStack = NSStackView()
    private let editField = NSTextField()
    private var path = ""
    private var crumbs: [Breadcrumb] = []
    private(set) var isEditing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.control
        layer?.borderWidth = 1
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("Address bar"))

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        crumbStack.orientation = .horizontal
        crumbStack.spacing = 0
        crumbStack.detachesHiddenViews = true
        crumbStack.translatesAutoresizingMaskIntoConstraints = false
        // Don't push the window size. When short of room, hide pieces from the front instead of overlapping them (visibility priority).
        // Don't push the window size. When short of room, layout() hides pieces from the front.
        crumbStack.setClippingResistancePriority(.defaultLow, for: .horizontal)
        addSubview(crumbStack)

        editField.translatesAutoresizingMaskIntoConstraints = false
        editField.isBordered = false
        editField.drawsBackground = false
        editField.focusRingType = .none
        editField.font = .systemFont(ofSize: Theme.Font.body)
        editField.textColor = Theme.primaryText
        editField.lineBreakMode = .byTruncatingHead
        editField.cell?.isScrollable = true
        editField.delegate = self
        editField.isHidden = true
        editField.setAccessibilityLabel(L("Address"))
        addSubview(editField)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.Metric.addressBoxHeight),
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            crumbStack.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            crumbStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            crumbStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            editField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            editField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            editField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// Same border as the search field: normal, hovered, and accent while editing (DESIGN §2).
    private var isHovered = false { didSet { if isHovered != oldValue { updateColors() } } }

    private func updateColors() {
        FieldStyle.apply(to: self, focused: isEditing, hovered: isHovered)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    // MARK: Path buttons

    /// When short of room, hide pieces from the front, like Windows. The last piece always shows.
    /// NSStackView's visibility priority does not hide pieces when set not to push the window size, so this computes it directly.
    override func layout() {
        super.layout()
        let views = crumbStack.arrangedSubviews
        guard views.count >= 2 else { return }
        let available = bounds.width - 4 - crumbStack.frame.minX
        let pairs = stride(from: 0, to: views.count - 1, by: 2).map { (views[$0], views[$0 + 1]) }
        let widths = pairs.map { $0.0.fittingSize.width + $0.1.fittingSize.width }
        var total = widths.reduce(0, +)
        var firstVisible = 0
        while firstVisible < pairs.count - 1, total > available {
            total -= widths[firstVisible]
            firstVisible += 1
        }
        var changed = false
        for (index, pair) in pairs.enumerated() {
            let hide = index < firstVisible
            if pair.0.isHidden != hide { pair.0.isHidden = hide; pair.1.isHidden = hide; changed = true }
        }
        if changed { super.layout() }
    }

    func setLocation(crumbs: [Breadcrumb], path: String, icon: NSImage) {
        let pathChanged = self.path != path
        if iconView.image !== icon { iconView.image = icon }
        // Don't rebuild the buttons when the pieces are unchanged, so the address row is not redrawn on every tab switch or window show.
        guard crumbs != self.crumbs || crumbStack.arrangedSubviews.isEmpty else {
            self.path = path
            if isEditing, pathChanged { editField.stringValue = path }
            return
        }
        self.crumbs = crumbs
        self.path = path
        for view in crumbStack.arrangedSubviews { view.removeFromSuperview() }
        for (index, crumb) in crumbs.enumerated() {
            // Path piece. hoverFill on hover (DESIGN §4).
            let button = ThemedButton(title: crumb.title, symbol: nil, target: self, action: #selector(crumbClicked(_:)))
            button.horizontalPadding = 6
            button.tag = index
            button.lineBreakMode = .byTruncatingMiddle
            // Only the last piece can shrink. The rest hide whole instead of shrinking.
            let isLast = index == crumbs.count - 1
            button.setContentCompressionResistancePriority(isLast ? .defaultLow : .defaultHigh, for: .horizontal)
            button.toolTip = crumb.url.path
            crumbStack.addArrangedSubview(button)

            // › between pieces. Clicking it opens a subfolder menu (N4).
            let chevron = ThemedButton(title: "›", symbol: nil, target: self, action: #selector(chevronClicked(_:)))
            chevron.font = .systemFont(ofSize: 15, weight: .regular)
            chevron.horizontalPadding = 3
            chevron.fixedSize = NSSize(width: 18, height: 26)
            chevron.setAccessibilityLabel(L("Subfolders"))
            chevron.tag = index
            chevron.toolTip = L("Subfolders of %@", crumb.title)
            crumbStack.addArrangedSubview(chevron)
        }
        // Lay out right away. Deferring to the next layout makes the address row change a beat later than the rest of the new location.
        needsLayout = true
        layoutSubtreeIfNeeded()
        // If the location is unchanged, don't overwrite text being edited. This is also called when a tab is reattached.
        if isEditing, pathChanged { editField.stringValue = path }
    }

    @objc private func crumbClicked(_ sender: NSButton) {
        guard crumbs.indices.contains(sender.tag) else { return }
        onNavigate?(crumbs[sender.tag].url)
    }

    /// Clicking `>` shows that folder's subfolder menu. The folder is read in the background and the menu shows when done.
    @objc private func chevronClicked(_ sender: NSButton) {
        guard crumbs.indices.contains(sender.tag) else { return }
        let base = crumbs[sender.tag].url
        let showHidden = AppState.shared.showHidden
        let path = self.path
        Task { [weak self, weak sender] in
            let entries = await Task.detached(priority: .userInitiated) { () -> [(String, URL)] in
                if Location.isThisMac(base) {
                    return VolumeLister.volumes().map { ($0.name, $0.url) }
                }
                let folders = ((try? DirectoryLister.contents(of: base, showHidden: showHidden)) ?? []).filter(\.isNavigable)
                return FileSorter.sorted(folders, by: ExplorerCore.SortOrder()).map { ($0.name, $0.url) }
            }.value
            // Don't show it if another folder was opened or the window closed meanwhile.
            guard let self, let sender, sender.window != nil, self.path == path, !self.isEditing else { return }
            self.showFolderMenu(entries, below: sender)
        }
    }

    /// Folders put in one menu with icons. The rest are not cut off but grouped in a "More" submenu (L2).
    private static let menuPageSize = 200

    private func showFolderMenu(_ entries: [(String, URL)], below sender: NSButton) {
        let menu = NSMenu()
        for (title, url) in entries.prefix(Self.menuPageSize) {
            addFolderItem(to: menu, title: title, url: url)
        }
        var rest = entries.dropFirst(Self.menuPageSize)
        if !rest.isEmpty {
            menu.addItem(.separator())
            var parent = menu
            while !rest.isEmpty {
                let page = rest.prefix(Self.menuPageSize)
                rest = rest.dropFirst(Self.menuPageSize)
                let more = NSMenuItem(title: L("More (%d more)", page.count + rest.count), action: nil, keyEquivalent: "")
                let submenu = NSMenu()
                for (title, url) in page {
                    addFolderItem(to: submenu, title: title, url: url, icon: false)
                }
                more.submenu = submenu
                parent.addItem(more)
                if !rest.isEmpty { submenu.addItem(.separator()) }
                parent = submenu
            }
        }
        if menu.items.isEmpty {
            let empty = NSMenuItem(title: L("No subfolders"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        UI.popUp(menu, below: sender)
    }

    /// With icon false, use the plain folder symbol instead of reading each file's icon.
    private func addFolderItem(to menu: NSMenu, title: String, url: URL, icon withIcon: Bool = true) {
        let item = NSMenuItem(title: title, action: #selector(menuFolderChosen(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = url
        let icon = withIcon ? IconCache.shared.icon(for: url, side: 16) : UI.symbol("folder")
        icon.size = NSSize(width: 16, height: 16)
        item.image = icon
        menu.addItem(item)
    }

    @objc private func menuFolderChosen(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { onNavigate?(url) }
    }

    // MARK: Edit mode

    /// Clicking empty space between path buttons enters edit mode.
    override func mouseDown(with event: NSEvent) {
        if !isEditing { beginEditing() } else { super.mouseDown(with: event) }
    }

    func beginEditing(text: String? = nil) {
        isEditing = true
        crumbStack.isHidden = true
        editField.isHidden = false
        editField.stringValue = text ?? path
        updateColors()
        window?.makeFirstResponder(editField)
        editField.currentEditor()?.selectAll(nil)
    }

    /// Text being edited and its selection. Used to resume editing after switching tabs and back.
    struct Draft {
        let text: String
        let selection: NSRange
    }

    var draft: Draft? {
        guard isEditing else { return nil }
        let editor = editField.currentEditor()
        let text = editor?.string ?? editField.stringValue
        return Draft(text: text, selection: editor?.selectedRange ?? NSRange(location: (text as NSString).length, length: 0))
    }

    func resumeEditing(_ draft: Draft) {
        beginEditing(text: draft.text)
        let length = (draft.text as NSString).length
        let location = min(draft.selection.location, length)
        editField.currentEditor()?.selectedRange = NSRange(location: location,
                                                           length: min(draft.selection.length, length - location))
    }

    private func endEditing() {
        guard isEditing else { return }
        isEditing = false
        editField.isHidden = true
        crumbStack.isHidden = false
        updateColors()
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        let movement = (obj.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
        let text = editField.stringValue
        endEditing()
        if movement == .return {
            onSubmit?(text)
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            editField.stringValue = path
            endEditing()
            onEditingEnded?()
            return true
        }
        return false
    }
}

/// Rounded search field on the right. Turns off NSSearchField's default border and wraps it in the same shape as the address field.
@MainActor
final class SearchBox: NSView {
    let field: ThemedSearchField
    private var isFocused = false

    init(field: ThemedSearchField) {
        self.field = field
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Theme.Radius.control
        translatesAutoresizingMaskIntoConstraints = false
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: Theme.Font.body)
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Theme.Metric.addressBoxHeight),
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        field.onFocusChange = { [weak self] focused in
            self?.isFocused = focused
            self?.updateColors()
            self?.updateWidth()
        }
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// Clicking anywhere in the field starts input.
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(field)
    }

    private var isHovered = false { didSet { if isHovered != oldValue { updateColors() } } }

    private func updateColors() {
        FieldStyle.apply(to: self, focused: isFocused, hovered: isHovered)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    // MARK: Width

    /// 22% of the address row width normally (180–280), widening to 34% (240–400) while typing or with a search term.
    /// Priority sits below windowSizeStayPut (500) and above the address field's hugging (250). Higher would stop the window from widening.
    private var compactWidth: [NSLayoutConstraint] = []
    private var expandedWidth: [NSLayoutConstraint] = []

    func installWidth(relativeTo row: NSView) {
        func set(_ ratio: CGFloat, _ min: CGFloat, _ max: CGFloat) -> [NSLayoutConstraint] {
            let share = widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: ratio)
            share.priority = NSLayoutConstraint.Priority(300)
            return [share, widthAnchor.constraint(greaterThanOrEqualToConstant: min),
                    widthAnchor.constraint(lessThanOrEqualToConstant: max)]
        }
        compactWidth = set(0.22, 180, 280)
        expandedWidth = set(0.34, 240, 400)
        NSLayoutConstraint.activate(compactWidth)
    }

    private var isExpanded = false {
        didSet {
            guard isExpanded != oldValue, !compactWidth.isEmpty else { return }
            // If the window is not on screen, change at once without motion. Animating before the first layout makes the field fly into place.
            guard window?.isVisible == true else {
                NSLayoutConstraint.deactivate(isExpanded ? compactWidth : expandedWidth)
                NSLayoutConstraint.activate(isExpanded ? expandedWidth : compactWidth)
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.allowsImplicitAnimation = true
                NSLayoutConstraint.deactivate(isExpanded ? compactWidth : expandedWidth)
                NSLayoutConstraint.activate(isExpanded ? expandedWidth : compactWidth)
                superview?.layoutSubtreeIfNeeded()
            }
        }
    }

    /// Called when the search term changes or input ends.
    func updateWidth() {
        isExpanded = isFocused || !field.stringValue.isEmpty
    }
}

/// Search field that reports when input starts and ends. Used for the search field border color.
@MainActor
final class ThemedSearchField: NSSearchField {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange?(true) }
        return accepted
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onFocusChange?(false)
    }
}
