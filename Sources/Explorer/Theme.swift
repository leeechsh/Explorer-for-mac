import AppKit

/// Colors and sizes for the whole app. Every view uses only these tokens.
/// Colors are dynamic light/dark NSColors, so they change with the appearance. Only CGColor uses need repainting.
@MainActor
enum Theme {
    // MARK: Colors

    static let accent = dynamic(light: hex(0x005FB8), dark: hex(0x60CDFF))
    /// Surface system. Each step from the outer frame to the inner content is one shade lighter (in dark mode the content is deepest).
    /// chrome (tab strip, title bar) → sidebar (navigation pane) → toolbar (active tab, address row, command bar) → content (file list).
    /// Neighboring surfaces differ by 2–4% in brightness, so the layers show without borders.
    @MainActor
    enum Surface {
        static let chrome = dynamic(light: hex(0xE9EAEC), dark: hex(0x1A1A1C))
        static let sidebar = dynamic(light: hex(0xF1F2F4), dark: hex(0x222224))
        static let toolbar = dynamic(light: hex(0xF8F8FA), dark: hex(0x2A2A2C))
        static let content = dynamic(light: hex(0xFFFFFF), dark: hex(0x1D1D1F))
        /// Address and search fields. White like the content in light mode, one step deeper than the toolbar in dark mode.
        static let field = dynamic(light: hex(0xFFFFFF), dark: hex(0x1F1F21))
        /// Surfaces floating above content, such as cards in dialogs and the progress window.
        static let raised = dynamic(light: hex(0xF8F8FA), dark: hex(0x2C2C2E))
    }

    static let windowBackground = Surface.sidebar
    static let toolbarBackground = Surface.toolbar
    static let tabStripBackground = Surface.chrome
    static let contentBackground = Surface.content
    /// Input field borders in three states: normal, hovered, and editing (accent) (DESIGN §2).
    static let fieldBorder = dynamic(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.09))
    static let fieldBorderHover = dynamic(light: NSColor(white: 0, alpha: 0.18), dark: NSColor(white: 1, alpha: 0.16))
    static let hoverFill = dynamic(light: NSColor(white: 0, alpha: 0.04), dark: NSColor(white: 1, alpha: 0.06))
    /// A button being pressed. One step darker than hoverFill.
    static let pressedFill = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.10))
    static let selectionFill = dynamic(light: hex(0xCCE4F7), dark: hex(0x0F3A5A))
    /// Mouse over a selected row.
    static let selectionHoverFill = dynamic(light: hex(0xBBDBF4), dark: hex(0x134669))
    /// Selection while the window is inactive.
    static let inactiveSelectionFill = dynamic(light: hex(0xE5E5E5), dark: hex(0x3A3A3A))
    static let primaryText = dynamic(light: hex(0x1A1A1A), dark: hex(0xF3F3F3))
    static let secondaryText = dynamic(light: hex(0x5D5D5D), dark: hex(0xA0A0A0))
    static let divider = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.08))
    /// Opacity of disabled command icons and text. At 0.3 they sank into the background and were hard to make out.
    static let disabledAlpha: CGFloat = 0.42
    static let fieldBackground = Surface.field
    static let folderBody = hex(0xFFC83D)
    static let folderTab = hex(0xE8A82A)
    static let driveCritical = hex(0xC42B1C)

    /// Red at 90% used or more (as in Windows).
    static func driveBar(usedFraction: Double) -> NSColor {
        usedFraction >= 0.9 ? driveCritical : accent
    }

    // MARK: Sizes

    enum Radius {
        static let control: CGFloat = 6
        static let selection: CGFloat = 4
        static let card: CGFloat = 8
    }

    enum Font {
        static let body: CGFloat = 13
        static let secondary: CGFloat = 12
        static let status: CGFloat = 11
    }

    /// 4, 8, 12, 16 spacing scale (DESIGN §6).
    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Metric {
        static let tabStripHeight: CGFloat = 40
        static let addressRowHeight: CGFloat = 44
        static let addressBoxHeight: CGFloat = 32
        static let commandBarHeight: CGFloat = 40
        static let statusBarHeight: CGFloat = 24
        static let rowHeight: CGFloat = 28
        static let navIndent: CGFloat = 16
    }

    // MARK: Helpers

    static func hex(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        }
    }

    static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// Resolves a dynamic color for this appearance into a CGColor. Used for layer colors.
    static func cg(_ color: NSColor, in view: NSView) -> CGColor {
        var result = color.cgColor
        view.effectiveAppearance.performAsCurrentDrawingAppearance { result = color.cgColor }
        return result
    }

    /// Command bar icons: hierarchical symbols with a subtle touch of the accent color.
    static func commandSymbol(_ name: String, _ label: String? = nil, size: CGFloat = 15) -> NSImage {
        let tint = NSColor(name: nil) { appearance in
            let base = isDark(appearance) ? hex(0xE6E6E6) : hex(0x2B2B2B)
            let accentColor = isDark(appearance) ? hex(0x60CDFF) : hex(0x005FB8)
            return base.blended(withFraction: 0.2, of: accentColor) ?? base
        }
        // Drawn as thin monochrome symbols so they don't stand out next to text buttons (sort, view). Hierarchical symbols have faint secondary layers that
        // nearly vanish when disabled, and palette coloring fills the front layer of stacked symbols such as doc.on.clipboard and looks heavy.
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .light)
            .applying(.preferringMonochrome())
            .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
        let image = NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
        return image.withSymbolConfiguration(config) ?? image
    }

    /// Monochrome symbol. The drawing side sets the color (contentTintColor).
    static func symbol(_ name: String, _ label: String? = nil, size: CGFloat = 13,
                       weight: NSFont.Weight = .regular) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
        return image.withSymbolConfiguration(.init(pointSize: size, weight: weight)) ?? image
    }
}

// MARK: - Input field border

@MainActor
enum FieldStyle {
    /// Background and border shared by the address and search fields. 1.5 pt accent while editing.
    static func apply(to view: NSView, focused: Bool, hovered: Bool) {
        guard let layer = view.layer else { return }
        layer.cornerRadius = Theme.Radius.control
        layer.backgroundColor = Theme.cg(Theme.Surface.field, in: view)
        let border = focused ? Theme.accent : hovered ? Theme.fieldBorderHover : Theme.fieldBorder
        layer.borderColor = Theme.cg(border, in: view)
        layer.borderWidth = focused ? 1.5 : 1
    }
}

// MARK: - Scroll bars

/// Thin overlay scroll bar. 6 pt normally, thickening to 9 pt on hover. The track is not drawn.
/// Even with the system set to "Always", it floats over the content and takes no space.
@MainActor
final class ThinScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func drawKnob() {
        var rect = rect(for: .knob)
        guard !rect.isEmpty else { return }
        let vertical = bounds.height > bounds.width
        let thickness: CGFloat = isHovered ? 9 : 6
        if vertical {
            rect = NSRect(x: bounds.maxX - thickness - 2, y: rect.minY + 2, width: thickness, height: rect.height - 4)
        } else {
            rect = NSRect(x: rect.minX + 2, y: bounds.maxY - thickness - 2, width: rect.width - 4, height: thickness)
        }
        let color = Theme.dynamic(light: NSColor(white: 0, alpha: isHovered ? 0.45 : 0.32),
                                  dark: NSColor(white: 1, alpha: isHovered ? 0.50 : 0.36))
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: thickness / 2, yRadius: thickness / 2).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); isHovered = true }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); isHovered = false }
}

/// Scroll view that stays overlay even when the system setting changes.
@MainActor
final class OverlayScrollView: NSScrollView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        verticalScroller = ThinScroller()
        horizontalScroller = ThinScroller()
        scrollerStyle = .overlay
        autohidesScrollers = true
        NotificationCenter.default.addObserver(self, selector: #selector(styleChanged(_:)),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func styleChanged(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in self?.scrollerStyle = .overlay }
    }

    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}

// MARK: - Materials

/// Mica-like background for the tab strip and navigation pane: a light windowBackground wash over the translucent material behind the window.
@MainActor
final class MicaView: NSVisualEffectView {
    private let tint = NSView()
    private let tintAlpha: CGFloat
    private let tintColor: NSColor

    init(tintAlpha: CGFloat = 0.78, color: NSColor? = nil) {
        self.tintAlpha = tintAlpha
        tintColor = color ?? Theme.windowBackground
        super.init(frame: .zero)
        material = .underWindowBackground
        blendingMode = .behindWindow
        state = .followsWindowActiveState
        tint.wantsLayer = true
        UI.pin(tint, to: self)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        tint.layer?.backgroundColor = Theme.cg(tintColor.withAlphaComponent(tintAlpha), in: self)
    }
}

/// Background painted in a single color. Repainted when the appearance changes.
@MainActor
class FillView: NSView {
    var fillColor: NSColor { didSet { needsDisplay = true } }
    /// Draws a divider along the bottom.
    var bottomDivider = false { didSet { needsDisplay = true } }
    var topDivider = false { didSet { needsDisplay = true } }

    init(_ color: NSColor) {
        fillColor = color
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        fillColor.setFill()
        bounds.fill()
        Theme.divider.setFill()
        let y = isFlipped ? bounds.maxY - 1 : 0
        if bottomDivider { NSRect(x: 0, y: y, width: bounds.width, height: 1).fill() }
        if topDivider { NSRect(x: 0, y: isFlipped ? 0 : bounds.maxY - 1, width: bounds.width, height: 1).fill() }
    }
}

// MARK: - Buttons

/// Borderless button painting hoverFill on hover and pressedFill when pressed.
/// circle makes it round (address row ← → ↑ ⟳); accent gives a pale accent background with accent text (New).
@MainActor
class ThemedButton: NSButton {
    enum Shape { case rounded, circle }
    var shape: Shape = .rounded { didSet { needsDisplay = true } }
    var isAccent = false { didSet { updateTint(); needsDisplay = true } }
    /// Paints the selection color when on (view mode toggles and the like).
    var isToggled = false { didSet { needsDisplay = true } }
    /// Down arrow (▾) shown next to the text.
    var showsMenuIndicator = false { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    private var isHovered = false { didSet { needsDisplay = true } }
    var horizontalPadding: CGFloat = 8 { didSet { invalidateIntrinsicContentSize() } }
    var fixedSize: NSSize? { didSet { invalidateIntrinsicContentSize() } }
    /// Width fits the content; only the height is fixed.
    var fixedHeight: CGFloat? { didSet { invalidateIntrinsicContentSize() } }

    convenience init(symbol: NSImage, tip: String, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        image = symbol
        title = ""
        imagePosition = .imageOnly
        self.target = target
        self.action = action
        toolTip = tip
        setAccessibilityLabel(tip)
    }

    convenience init(title: String, symbol: NSImage?, target: AnyObject?, action: Selector?) {
        self.init(frame: .zero)
        self.title = title
        image = symbol
        imagePosition = symbol == nil ? .noImage : .imageLeading
        self.target = target
        self.action = action
        setAccessibilityLabel(title)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        bezelStyle = .regularSquare
        setButtonType(.momentaryChange)
        font = .systemFont(ofSize: Theme.Font.body)
        focusRingType = .none
        translatesAutoresizingMaskIntoConstraints = false
        updateTint()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateTint() {
        contentTintColor = isAccent ? Theme.accent : Theme.primaryText
    }

    override var intrinsicContentSize: NSSize {
        if let fixedSize { return fixedSize }
        var width = horizontalPadding * 2
        let hasTitle = !title.isEmpty
        if let image, imagePosition != .noImage { width += image.size.width }
        if hasTitle {
            if image != nil, imagePosition != .noImage { width += 6 }
            width += (title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 13)]).width.rounded(.up)
        }
        if showsMenuIndicator { width += 14 }
        return NSSize(width: max(width, 28), height: fixedHeight ?? 30)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        // The press may have been released outside the button.
        isHovered = bounds.contains(convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil))
    }

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds
        let path: NSBezierPath
        switch shape {
        case .circle:
            let side = min(rect.width, rect.height)
            path = NSBezierPath(ovalIn: NSRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
        case .rounded:
            path = NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.control, yRadius: Theme.Radius.control)
        }
        if isAccent {
            // A 12% accent background instead of solid blue (DESIGN §6). 18% on hover, 24% when pressed.
            let alpha: CGFloat = !isEnabled ? 0.06 : isHighlighted ? 0.24 : isHovered ? 0.18 : 0.12
            Theme.accent.withAlphaComponent(alpha).setFill()
            path.fill()
        } else if isEnabled, isHighlighted {
            Theme.pressedFill.setFill(); path.fill()
        } else if isToggled {
            Theme.selectionFill.setFill(); path.fill()
        } else if isEnabled, isHovered {
            Theme.hoverFill.setFill(); path.fill()
        }

        let textColor: NSColor = isAccent ? Theme.accent : Theme.primaryText
        let alpha: CGFloat = isEnabled ? 1 : Theme.disabledAlpha
        var titleSize = NSSize.zero
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? .systemFont(ofSize: 13),
                                                         .foregroundColor: textColor.withAlphaComponent(alpha)]
        if !title.isEmpty { titleSize = (title as NSString).size(withAttributes: attributes) }
        let imageSize = (imagePosition == .noImage ? nil : image?.size) ?? .zero
        let gap: CGFloat = imageSize.width > 0 && titleSize.width > 0 ? 6 : 0
        let indicator: CGFloat = showsMenuIndicator ? 14 : 0
        let total = imageSize.width + gap + titleSize.width + indicator
        var x = (rect.width - total) / 2
        if let image, imageSize.width > 0 {
            let imageRect = NSRect(x: x.rounded(), y: ((rect.height - imageSize.height) / 2).rounded(),
                                   width: imageSize.width, height: imageSize.height)
            if image.isTemplate {
                tinted(image, textColor).draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: alpha,
                                              respectFlipped: true, hints: nil)
            } else {
                image.draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
            }
            x += imageSize.width + gap
        }
        if titleSize.width > 0 {
            (title as NSString).draw(at: NSPoint(x: x, y: (rect.height - titleSize.height) / 2), withAttributes: attributes)
            x += titleSize.width
        }
        if showsMenuIndicator {
            let chevron = tinted(Theme.symbol("chevron.down", size: 9, weight: .semibold), textColor)
            let size = chevron.size
            chevron.draw(in: NSRect(x: x + 14 - size.width - 1, y: ((rect.height - size.height) / 2).rounded(),
                                    width: size.width, height: size.height),
                         from: .zero, operation: .sourceOver, fraction: alpha * 0.8, respectFlipped: true, hints: nil)
        }
    }

    private func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        guard image.isTemplate else { return image }
        let result = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return result
    }
}

/// Split view that paints the dividers between areas with the token color.
@MainActor
final class ThemedSplitView: NSSplitView {
    override var dividerColor: NSColor { Theme.divider }
}

// MARK: - Selected rows

/// Row that paints a rounded selection highlight (radius 4) and hover (DESIGN §1, selection).
/// With showsAccentBar, a short vertical accent bar sits left of the selected item (navigation pane).
@MainActor
final class ThemedRowView: NSTableRowView {
    var showsAccentBar = false
    var horizontalInset: CGFloat = 4
    /// Top inset left unhighlighted (the gap above navigation pane section headers).
    var topInset: CGFloat = 0
    var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override var isEmphasized: Bool { get { false } set {} }

    private var highlightRect: NSRect {
        var rect = bounds
        rect.size.height -= topInset
        if isFlipped { rect.origin.y += topInset }
        return rect.insetBy(dx: horizontalInset, dy: 1)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isHovered, !isSelected else { return }
        Theme.hoverFill.setFill()
        NSBezierPath(roundedRect: highlightRect, xRadius: Theme.Radius.selection, yRadius: Theme.Radius.selection).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let active = window?.isKeyWindow == true
        let color = !active ? Theme.inactiveSelectionFill : (isHovered ? Theme.selectionHoverFill : Theme.selectionFill)
        color.setFill()
        let rect = highlightRect
        NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.selection, yRadius: Theme.Radius.selection).fill()
        if showsAccentBar {
            (active ? Theme.accent : Theme.secondaryText).setFill()
            let bar = NSRect(x: rect.minX, y: rect.midY - 8, width: 3, height: 16)
            NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}
