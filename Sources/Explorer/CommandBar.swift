import AppKit

/// Command bar: "New ▾", the cut, copy, paste, rename and delete icon group, a divider,
/// then "Sort ▾", "View ▾" and "···" (DESIGN §1). Same background as the address row with no divider above, so they read as one block.
/// A single divider below separates the toolbar area from the content (DESIGN §6).
@MainActor
final class CommandBar: FillView {
    private weak var browser: BrowserViewController?
    private var newButton: ThemedButton!
    private var cutButton: ThemedButton!
    private var copyButton: ThemedButton!
    private var pasteButton: ThemedButton!
    private var renameButton: ThemedButton!
    private var deleteButton: ThemedButton!

    init(browser: BrowserViewController) {
        self.browser = browser
        super.init(Theme.toolbarBackground)
        bottomDivider = true
        typealias B = BrowserViewController

        // "New" is a menu button shaped like Sort and View too, with no accent background.
        newButton = textButton(L("New"), symbol: "plus", action: #selector(showNewMenu(_:)))
        cutButton = UI.toolButton("scissors", tip: L("Cut (⌘X)"), target: browser, action: #selector(B.cut(_:)))
        copyButton = UI.toolButton("doc.on.doc", tip: L("Copy (⌘C)"), target: browser, action: #selector(B.copy(_:)))
        pasteButton = UI.toolButton("clipboard", tip: L("Paste (⌘V)"), target: browser, action: #selector(B.paste(_:)))
        renameButton = UI.toolButton("character.cursor.ibeam", tip: L("Rename (F2)"), target: browser,
                                     action: #selector(B.renameSelection(_:)))
        deleteButton = UI.toolButton("trash", tip: L("Delete (⌦)"), target: browser, action: #selector(B.moveToTrash(_:)))
        let sortButton = textButton(L("Sort"), symbol: "arrow.up.arrow.down", action: #selector(showSortMenu(_:)))
        let viewButton = textButton(L("View"), symbol: "rectangle.grid.1x2", action: #selector(showViewMenu(_:)))
        let moreButton = UI.toolButton("ellipsis", tip: L("See more"), target: self, action: #selector(showMoreMenu(_:)))

        // All buttons are 32 tall, icon buttons 32×32 squares, 2 between buttons and 8 on each side of the divider.
        for button in [cutButton, copyButton, pasteButton, renameButton, deleteButton, moreButton] as [ThemedButton] {
            button.fixedSize = NSSize(width: Self.buttonHeight, height: Self.buttonHeight)
        }
        for button in [newButton!, sortButton, viewButton] { button.fixedHeight = Self.buttonHeight; button.horizontalPadding = 10 }
        let stack = NSStackView(views: [newButton, separator(), cutButton, copyButton, pasteButton, renameButton,
                                        deleteButton, separator(), sortButton, viewButton, separator(), moreButton])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Theme.Space.m, bottom: 0, right: Theme.Space.m)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    static let buttonHeight: CGFloat = 32

    private func textButton(_ title: String, symbol: String, action: Selector) -> ThemedButton {
        let button = ThemedButton(title: title, symbol: Theme.commandSymbol(symbol, title), target: self, action: action)
        button.showsMenuIndicator = true
        return button
    }

    private func separator() -> NSView {
        let line = FillView(Theme.divider)
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 20).isActive = true
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        let holder = NSView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(line)
        NSLayoutConstraint.activate([
            holder.widthAnchor.constraint(equalToConstant: Theme.Space.s * 2 - 4 + 1),
            holder.heightAnchor.constraint(equalToConstant: 20),
            line.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            line.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
        ])
        return holder
    }

    func update(hasSelection: Bool, singleSelection: Bool, canPaste: Bool, canCreate: Bool) {
        newButton.isEnabled = canCreate
        cutButton.isEnabled = hasSelection
        copyButton.isEnabled = hasSelection
        deleteButton.isEnabled = hasSelection
        renameButton.isEnabled = singleSelection
        pasteButton.isEnabled = canPaste
    }

    @objc private func showNewMenu(_ sender: NSButton) {
        if let menu = browser?.newMenu() { UI.popUp(menu, below: sender) }
    }

    @objc private func showSortMenu(_ sender: NSButton) {
        if let menu = browser?.sortMenu() { UI.popUp(menu, below: sender) }
    }

    @objc private func showViewMenu(_ sender: NSButton) {
        if let menu = browser?.viewMenu() { UI.popUp(menu, below: sender) }
    }

    @objc private func showMoreMenu(_ sender: NSButton) {
        if let menu = browser?.moreMenu() { UI.popUp(menu, below: sender) }
    }
}

/// V6 status bar and view mode buttons. 24 tall, 11 pt text (DESIGN §4).
@MainActor
final class StatusBar: FillView {
    var onModeChange: ((ViewMode) -> Void)?
    private let countLabel = UI.label("", size: Theme.Font.status)
    private let selectionLabel = UI.label("", size: Theme.Font.status)
    private let activityLabel = UI.label("", size: Theme.Font.status, color: Theme.secondaryText)
    private let detailsButton = ThemedButton(symbol: Theme.symbol("list.bullet", L("Details"), size: 11), tip: L("Details (⌘1)"),
                                             target: nil, action: nil)
    private let iconsButton = ThemedButton(symbol: Theme.symbol("square.grid.2x2", L("Large icons"), size: 11),
                                           tip: L("Large icons (⌘4)"), target: nil, action: nil)

    init() {
        super.init(Theme.contentBackground)
        topDivider = true
        for (button, tag) in [(detailsButton, 0), (iconsButton, 1)] {
            button.tag = tag
            button.target = self
            button.action = #selector(modeChanged(_:))
            button.fixedSize = NSSize(width: 26, height: 20)
            button.setAccessibilityRole(.radioButton)
        }
        let modeStack = NSStackView(views: [detailsButton, iconsButton])
        modeStack.spacing = 2
        modeStack.translatesAutoresizingMaskIntoConstraints = false

        for view in [countLabel, selectionLabel, activityLabel, modeStack] as [NSView] { addSubview(view) }
        NSLayoutConstraint.activate([
            countLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            selectionLabel.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 24),
            selectionLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            activityLabel.leadingAnchor.constraint(equalTo: selectionLabel.trailingAnchor, constant: 24),
            activityLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            activityLabel.trailingAnchor.constraint(lessThanOrEqualTo: modeStack.leadingAnchor, constant: -12),
            modeStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            modeStack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(count: Int, selectedCount: Int, selectedSize: String?) {
        countLabel.stringValue = L(count: count)
        if selectedCount > 0 {
            selectionLabel.stringValue = (selectedCount == 1 ? L("1 item selected") : L("%d items selected", selectedCount))
                + (selectedSize.map { " \($0)" } ?? "")
        } else {
            selectionLabel.stringValue = ""
        }
    }

    func setActivity(_ text: String?) {
        activityLabel.stringValue = text ?? ""
    }

    func setMode(_ mode: ViewMode) {
        detailsButton.isToggled = mode == .details
        iconsButton.isToggled = mode == .largeIcons
        detailsButton.setAccessibilityValue(mode == .details)
        iconsButton.setAccessibilityValue(mode == .largeIcons)
    }

    @objc private func modeChanged(_ sender: NSButton) {
        onModeChange?(sender.tag == 0 ? .details : .largeIcons)
    }
}
