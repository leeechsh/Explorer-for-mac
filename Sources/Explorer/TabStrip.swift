import AppKit

/// Tab strip in place of the title bar (DESIGN §4). Each tab has a folder icon, name and close button, with a "+" button at the end.
/// The active tab flows into the toolbar area below in the same color. Dragging empty space moves the window; double-clicking zooms it.
/// Tabs are drawn directly without subviews, and the click position tells which part was hit.
/// With many tabs, they shrink to a minimum width; if they still overflow, only the tab area scrolls horizontally. The "+" button stays at the right end,
/// and scrolling keeps the active tab visible (RD-M2). Left and right arrow buttons appear at the tab area's ends only on overflow (DESIGN §6).
@MainActor
final class TabStripView: NSView {
    struct Tab {
        var title: String
        var icon: NSImage
        var toolTip: String
    }

    /// Vertical center of tab content (icon and name). The traffic lights align to this height too.
    static let tabCenterFromTop: CGFloat = 23
    /// Width the traffic lights take on the left.
    static let trafficLightInset: CGFloat = 84
    private static let tabTop: CGFloat = 6
    /// Keeps a single tab from getting too wide, like Chrome and Safari.
    private static let maxTabWidth: CGFloat = 200
    private static let minTabWidth: CGFloat = 72
    /// The active tab always shows its close button, so it is wider to keep a few characters of the name visible.
    private static let minSelectedTabWidth: CGFloat = 120
    private static let plusWidth: CGFloat = 36
    private static let arrowWidth: CGFloat = 28
    /// Fill of the hovered tab: the active tab color (toolbar area) at half strength.
    private static let hoverFill = Theme.dynamic(light: Theme.hex(0xF8F8FA).withAlphaComponent(0.55),
                                                 dark: Theme.hex(0x2A2A2C).withAlphaComponent(0.6))

    var tabs: [Tab] = [] { didSet { tabsChanged() } }
    var selectedIndex = 0 { didSet { layoutChanged() } }
    var leadingInset: CGFloat = TabStripView.trafficLightInset { didSet { layoutChanged() } }

    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    var onNew: (() -> Void)?
    var onMove: ((Int, Int) -> Void)?

    private enum Part: Equatable { case tab(Int), close(Int), plus, scrollLeft, scrollRight, none }
    private var hovered: Part = .none { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed: Part = .none { didSet { if pressed != oldValue { needsDisplay = true } } }
    private var accessibilityTabs: [TabAccessibilityElement] = []
    /// How far the tab area is pushed left when tabs overflow.
    private var scrollOffset: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)
        setAccessibilityLabel(L("Tabs"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    /// The window server drags the title bar area (about the top 28 pt) itself to move the window. AppKit exempts only views that can become
    /// first responder, handle mouseDown themselves and return false from mouseDownCanMoveWindow.
    /// So this answers that it can become first responder but never actually does. Clicking a tab leaves input focus in the list,
    /// and Tab key navigation skips it. Without this, grabbing the top of a tab and dragging moved the window instead of the tab.
    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { false }
    override var canBecomeKeyView: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Layout

    /// Width without the "+" button. The arrow buttons are not subtracted yet.
    private var stripWidth: CGFloat {
        max(0, bounds.width - leadingInset - Self.plusWidth - 16)
    }

    /// Tabs do not fit even at minimum width. Only then are the left and right arrows shown.
    private var overflows: Bool {
        guard !tabs.isEmpty else { return false }
        return CGFloat(tabs.count - 1) * Self.minTabWidth + Self.minSelectedTabWidth > stripWidth
    }

    /// x where the first tab starts. On overflow, pushed right by the left arrow's width.
    private var tabsStart: CGFloat {
        leadingInset + (overflows ? Self.arrowWidth : 0)
    }

    /// Width available for tabs, without the "+" button and arrows.
    private var availableWidth: CGFloat {
        max(0, stripWidth - (overflows ? Self.arrowWidth * 2 : 0))
    }

    /// Inactive tab width. All tabs share one width, but if the active tab would go below its minimum, only the active tab widens.
    private var tabWidth: CGFloat {
        guard !tabs.isEmpty else { return Self.maxTabWidth }
        let even = (availableWidth / CGFloat(tabs.count)).rounded(.down)
        guard even < Self.minSelectedTabWidth, tabs.count > 1 else {
            return max(Self.minTabWidth, min(Self.maxTabWidth, even))
        }
        let rest = ((availableWidth - Self.minSelectedTabWidth) / CGFloat(tabs.count - 1)).rounded(.down)
        return max(Self.minTabWidth, min(Self.maxTabWidth, rest))
    }

    private var selectedTabWidth: CGFloat {
        max(tabWidth, min(Self.minSelectedTabWidth, availableWidth))
    }

    private func width(of index: Int) -> CGFloat {
        index == selectedIndex ? selectedTabWidth : tabWidth
    }

    /// Left edge of a tab before scrolling. Tabs after the active tab shift by the extra width it took.
    private func tabStart(_ index: Int) -> CGFloat {
        CGFloat(index) * tabWidth + (index > selectedIndex ? selectedTabWidth - tabWidth : 0)
    }

    private var totalTabsWidth: CGFloat {
        tabs.isEmpty ? 0 : tabStart(tabs.count - 1) + width(of: tabs.count - 1)
    }

    private var maxScrollOffset: CGFloat {
        max(0, totalTabsWidth - availableWidth)
    }

    /// Area where tabs show. Overflowing tabs are clipped outside it. Extra room on the left for the curved feet under the active tab.
    private var tabArea: NSRect {
        NSRect(x: tabsStart - 10, y: 0, width: availableWidth + 16, height: bounds.height)
    }

    private func tabRect(_ index: Int) -> NSRect {
        NSRect(x: tabsStart + tabStart(index) - scrollOffset, y: Self.tabTop,
               width: width(of: index), height: bounds.height - Self.tabTop)
    }

    private func closeRect(_ index: Int) -> NSRect {
        let tab = tabRect(index)
        return NSRect(x: tab.maxX - 30, y: Self.tabCenterFromTop - 11, width: 22, height: 22)
    }

    private func showsClose(_ index: Int) -> Bool {
        index == selectedIndex || tabWidth >= 110 || hovered == .tab(index) || hovered == .close(index)
    }

    private var plusRect: NSRect {
        let x = tabs.isEmpty ? leadingInset
            : overflows ? rightArrowRect.maxX + 4 : min(tabRect(tabs.count - 1).maxX, tabsStart + availableWidth) + 4
        return NSRect(x: x, y: Self.tabCenterFromTop - 14, width: Self.plusWidth - 4, height: 28)
    }

    private var leftArrowRect: NSRect {
        NSRect(x: leadingInset, y: Self.tabCenterFromTop - 12, width: Self.arrowWidth - 4, height: 24)
    }

    private var rightArrowRect: NSRect {
        NSRect(x: tabsStart + availableWidth + 4, y: Self.tabCenterFromTop - 12, width: Self.arrowWidth - 4, height: 24)
    }

    private func part(at point: NSPoint) -> Part {
        if plusRect.contains(point) { return .plus }
        if overflows {
            if leftArrowRect.contains(point) { return .scrollLeft }
            if rightArrowRect.contains(point) { return .scrollRight }
        }
        guard tabArea.contains(point) else { return .none }
        for index in tabs.indices where tabRect(index).contains(point) {
            if showsClose(index), closeRect(index).insetBy(dx: -2, dy: -2).contains(point) { return .close(index) }
            return .tab(index)
        }
        return .none
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutChanged()
    }

    private func tabsChanged() {
        if case .tab(let i) = hovered, i >= tabs.count { hovered = .none }
        if case .close(let i) = hovered, i >= tabs.count { hovered = .none }
        layoutChanged()
    }

    /// The width or tab count changed. Readjust scrolling and redraw.
    private func layoutChanged() {
        revealSelected()
        needsDisplay = true
        updateToolTips()
        updateAccessibility()
    }

    /// Scrolls so the active tab is fully visible inside the tab area.
    private func revealSelected() {
        var offset = min(scrollOffset, maxScrollOffset)
        if tabs.indices.contains(selectedIndex) {
            let start = tabStart(selectedIndex), end = start + selectedTabWidth
            if start < offset { offset = start }
            if end > offset + availableWidth { offset = end - availableWidth }
        }
        setScrollOffset(offset)
    }

    private func setScrollOffset(_ offset: CGFloat) {
        let clamped = max(0, min(maxScrollOffset, offset.rounded()))
        guard clamped != scrollOffset else { return }
        scrollOffset = clamped
        needsDisplay = true
        updateToolTips()
        updateAccessibility()
    }

    /// On overflow, the scroll wheel or trackpad pushes the tab area left and right.
    override func scrollWheel(with event: NSEvent) {
        guard maxScrollOffset > 0 else { return super.scrollWheel(with: event) }
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        let step = event.hasPreciseScrollingDeltas ? delta : delta * 20
        setScrollOffset(scrollOffset - step)
        hovered = part(at: convert(event.locationInWindow, from: nil))
    }

    private func updateToolTips() {
        removeAllToolTips()
        let area = tabArea
        for (index, tab) in tabs.enumerated() {
            let rect = tabRect(index).intersection(area)
            if !rect.isEmpty { addToolTip(rect, owner: tab.toolTip as NSString, userData: nil) }
        }
        addToolTip(plusRect, owner: L("New tab (⌘T)") as NSString, userData: nil)
        if overflows {
            addToolTip(leftArrowRect, owner: L("Show Previous Tab") as NSString, userData: nil)
            addToolTip(rightArrowRect, owner: L("Show Next Tab") as NSString, userData: nil)
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let active = window?.isKeyWindow ?? true
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: tabArea).addClip()
        for index in tabs.indices where index != selectedIndex { drawTab(index, active: active) }
        if tabs.indices.contains(selectedIndex) { drawTab(selectedIndex, active: active) }
        NSGraphicsContext.restoreGraphicsState()
        if overflows {
            drawButton(.scrollLeft, symbol: "chevron.left", in: leftArrowRect, enabled: scrollOffset > 0)
            drawButton(.scrollRight, symbol: "chevron.right", in: rightArrowRect, enabled: scrollOffset < maxScrollOffset)
        }
        drawButton(.plus, symbol: "plus", in: plusRect, enabled: true)
    }

    private func drawTab(_ index: Int, active: Bool) {
        let rect = tabRect(index)
        let selected = index == selectedIndex
        if selected {
            // A faint shadow instead of a border makes it float; the bottom joins the toolbar area in the same color.
            let path = Self.activeTabPath(rect)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 3
            shadow.shadowOffset = NSSize(width: 0, height: 0)
            shadow.shadowColor = Theme.dynamic(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 0, alpha: 0.45))
            shadow.set()
            Theme.Surface.toolbar.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        } else {
            if hovered == .tab(index) || hovered == .close(index) || pressed == .tab(index) {
                // Hovered tab: previews the exact shape and place it would have when active (rounded top corners, curved feet)
                // with the toolbar color at half strength. Only the active tab gets the shadow.
                let fill = Self.activeTabPath(rect)
                Self.hoverFill.setFill()
                fill.fill()
            } else if index + 1 != selectedIndex, index + 1 < tabs.count,
                      hovered != .tab(index + 1), hovered != .close(index + 1) {
                // Short dividers between neighboring inactive tabs.
                Theme.divider.setFill()
                NSRect(x: rect.maxX - 0.5, y: Self.tabCenterFromTop - 8, width: 1, height: 16).fill()
            }
        }

        let tab = tabs[index]
        let iconRect = NSRect(x: rect.minX + 12, y: Self.tabCenterFromTop - 8, width: 16, height: 16)
        tab.icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: active || selected ? 1 : 0.7,
                      respectFlipped: true, hints: nil)

        let close = showsClose(index)
        let textRight = close ? closeRect(index).minX - 4 : rect.maxX - 10
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let color = selected ? Theme.primaryText : Theme.secondaryText
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: Theme.Font.secondary, weight: selected ? .medium : .regular),
            .foregroundColor: active ? color : Theme.secondaryText, .paragraphStyle: style,
        ]
        let textHeight: CGFloat = 16
        let textRect = NSRect(x: iconRect.maxX + 8, y: Self.tabCenterFromTop - textHeight / 2,
                              width: max(0, textRight - iconRect.maxX - 8), height: textHeight)
        (tab.title as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                     attributes: attributes)

        if close {
            let closeRect = closeRect(index)
            if hovered == .close(index) || pressed == .close(index) {
                (pressed == .close(index) ? Theme.pressedFill : Theme.hoverFill).setFill()
                NSBezierPath(roundedRect: closeRect, xRadius: 4, yRadius: 4).fill()
            }
            drawSymbol("xmark", size: 10, in: closeRect, color: Theme.primaryText.withAlphaComponent(0.85))
        }
    }

    /// Active tab shape: rounded top corners and bottom ends curving outward into the toolbar area.
    private static func activeTabPath(_ rect: NSRect) -> NSBezierPath {
        let r = Theme.Radius.card, flare: CGFloat = 8
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.minX - flare, y: rect.maxY))
        path.curve(to: NSPoint(x: rect.minX, y: rect.maxY - flare),
                   controlPoint1: NSPoint(x: rect.minX, y: rect.maxY), controlPoint2: NSPoint(x: rect.minX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + r))
        path.curve(to: NSPoint(x: rect.minX + r, y: rect.minY),
                   controlPoint1: NSPoint(x: rect.minX, y: rect.minY), controlPoint2: NSPoint(x: rect.minX, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX - r, y: rect.minY))
        path.curve(to: NSPoint(x: rect.maxX, y: rect.minY + r),
                   controlPoint1: NSPoint(x: rect.maxX, y: rect.minY), controlPoint2: NSPoint(x: rect.maxX, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - flare))
        path.curve(to: NSPoint(x: rect.maxX + flare, y: rect.maxY),
                   controlPoint1: NSPoint(x: rect.maxX, y: rect.maxY), controlPoint2: NSPoint(x: rect.maxX, y: rect.maxY))
        // Leave the bottom edge open so no divider is drawn there.
        return path
    }

    /// "+" and the left and right arrow buttons. An arrow is drawn dimmed once scrolled to its end.
    private func drawButton(_ part: Part, symbol: String, in rect: NSRect, enabled: Bool) {
        if enabled, hovered == part || pressed == part {
            (pressed == part ? Theme.pressedFill : Theme.hoverFill).setFill()
            NSBezierPath(roundedRect: rect, xRadius: Theme.Radius.control, yRadius: Theme.Radius.control).fill()
        }
        let color = enabled ? Theme.primaryText : Theme.primaryText.withAlphaComponent(Theme.disabledAlpha)
        drawSymbol(symbol, size: part == .plus ? 13 : 11, in: rect, color: color)
    }

    private func drawSymbol(_ name: String, size: CGFloat, in rect: NSRect, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let size = image.size
        image.draw(in: NSRect(x: (rect.midX - size.width / 2).rounded(), y: (rect.midY - size.height / 2).rounded(),
                              width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self)
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(windowKeyChanged(_:)), name: name, object: window)
        }
    }

    @objc private func windowKeyChanged(_ note: Notification) { needsDisplay = true }

    override func mouseMoved(with event: NSEvent) {
        hovered = part(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) { hovered = .none }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let hit = part(at: point)
        switch hit {
        case .none:
            if event.clickCount == 2 {
                Self.performTitlebarDoubleClick(window)
            } else {
                window?.performDrag(with: event)
            }
        case .tab(let index):
            onSelect?(index)
            trackTabDrag(from: index, event: event)
        case .close, .plus, .scrollLeft, .scrollRight:
            trackButton(hit)
        }
    }

    /// Drag a tab left or right to reorder. Tabs swap once the dragged tab's leading edge passes a neighbor's center,
    /// so wherever the tab was grabbed, dragging half a neighbor's width swaps them. The dragged tab stays inside the visible tab area,
    /// and on overflow, dragging to the area's end scrolls that way and moves past hidden tabs.
    private func trackTabDrag(from index: Int, event: NSEvent) {
        guard tabs.count > 1, let window else { return }
        var current = index
        let startX = convert(event.locationInWindow, from: nil).x
        // Distance from the tab's left edge to where it was grabbed. While dragging, the tab follows the pointer at this offset.
        let grab = startX - (tabsStart + tabStart(index) - scrollOffset)
        var x = startX
        var dragging = false
        hovered = .none

        // Left edge of the dragged tab (in tab strip coordinates), kept inside the visible area. Letting it leave the area
        // makes the scroll that keeps the active tab visible push it further, skipping several places at once.
        func draggedLeft() -> CGFloat {
            let width = width(of: current)
            let lower = scrollOffset
            let upper = min(totalTabsWidth, scrollOffset + availableWidth) - width
            return max(lower, min(upper, x - grab - tabsStart + scrollOffset))
        }
        func center(of index: Int) -> CGFloat { tabStart(index) + width(of: index) / 2 }
        func reorder() {
            while current + 1 < tabs.count, draggedLeft() + width(of: current) > center(of: current + 1) {
                onMove?(current, current + 1)
                current += 1
            }
            while current > 0, draggedLeft() < center(of: current - 1) {
                onMove?(current, current - 1)
                current -= 1
            }
        }
        /// Amount to scroll per step when the pointer sits on the tab area's edge. Faster the further past the edge.
        func autoscrollStep() -> CGFloat {
            guard overflows else { return 0 }
            let edge: CGFloat = 24
            let left = tabsStart + edge, right = tabsStart + availableWidth - edge
            if x < left { return -min(20, (left - x) / 3 + 2) }
            if x > right { return min(20, (x - right) / 3 + 2) }
            return 0
        }

        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 1.0 / 60)
        defer { NSEvent.stopPeriodicEvents() }
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            if next.type == .leftMouseUp { break }
            if next.type == .periodic {
                guard dragging else { continue }
                let step = autoscrollStep()
                guard step != 0 else { continue }
                setScrollOffset(scrollOffset + step)
            } else {
                x = convert(next.locationInWindow, from: nil).x
                if !dragging, abs(x - startX) <= 4 { continue }
                dragging = true
            }
            reorder()
        }
        // Mouse moves did not arrive during the drag, so hit-test the tab under the drop point again in their place.
        hovered = part(at: convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func trackButton(_ hit: Part) {
        guard let window else { return }
        pressed = hit
        var inside = true
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            inside = part(at: convert(next.locationInWindow, from: nil)) == hit
            pressed = inside ? hit : .none
            if next.type == .leftMouseUp { break }
        }
        pressed = .none
        guard inside else { return }
        switch hit {
        case .close(let index): onClose?(index)
        case .plus: onNew?()
        case .scrollLeft: setScrollOffset(scrollOffset - tabWidth)
        case .scrollRight: setScrollOffset(scrollOffset + tabWidth)
        default: break
        }
    }

    /// N8 middle click closes a tab.
    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return super.otherMouseUp(with: event) }
        switch part(at: convert(event.locationInWindow, from: nil)) {
        case .tab(let index), .close(let index): onClose?(index)
        case .none: onNew?()
        default: break
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber != 2 { super.otherMouseDown(with: event) }
    }

    /// Follows the system setting (double-click a window's title bar).
    static func performTitlebarDoubleClick(_ window: NSWindow?) {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window?.performMiniaturize(nil)
        case "None": break
        default: window?.performZoom(nil)
        }
    }

    // MARK: Accessibility

    private func updateAccessibility() {
        accessibilityTabs = tabs.indices.map { index in
            let element = TabAccessibilityElement(strip: self, index: index)
            element.setAccessibilityLabel(tabs[index].title)
            element.setAccessibilityFrameInParentSpace(tabRect(index))
            element.setAccessibilityValue(index == selectedIndex ? 1 : 0)
            return element
        }
        setAccessibilityChildren(accessibilityTabs)
    }

    fileprivate func pressTab(_ index: Int) { onSelect?(index) }
}

@MainActor
private final class TabAccessibilityElement: NSAccessibilityElement {
    weak var strip: TabStripView?
    let index: Int

    init(strip: TabStripView, index: Int) {
        self.strip = strip
        self.index = index
        super.init()
        setAccessibilityParent(strip)
        setAccessibilityRole(.radioButton)
        setAccessibilitySubrole(.tabButtonSubrole)
    }

    override func accessibilityPerformPress() -> Bool {
        strip?.pressTab(index)
        return true
    }
}
