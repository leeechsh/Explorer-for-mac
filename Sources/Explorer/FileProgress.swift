import AppKit
import ExplorerCore

/// Bridge between background work and the progress window. Creates Core's OperationProgress and passes on cancel.
/// When one job calls Core several times (duplicate), each batch gets a new OperationProgress and earlier batches' amounts are added in.
/// onUpdate comes from a background thread, so only the latest value is kept and one main thread delivery is queued at a time.
final class ProgressTicket: @unchecked Sendable {
    let id = UUID()
    private let lock = NSLock()
    private var cancelled = false
    private var current: OperationProgress?
    private var base = OperationProgressSnapshot(totalItems: 0, completedItems: 0, totalBytes: 0,
                                                 completedBytes: 0, currentName: "")
    private var latest: OperationProgressSnapshot?
    private var deliveryScheduled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func cancel() {
        let progress = lock.withLock { () -> OperationProgress? in
            cancelled = true
            return current
        }
        progress?.cancel()
    }

    /// One per Core call. If already canceled, it hands out one that starts canceled.
    func makeProgress() -> OperationProgress {
        let progress = OperationProgress { [weak self] snapshot in self?.receive(snapshot) }
        let wasCancelled = lock.withLock { () -> Bool in
            if let latest {
                base.totalItems = latest.totalItems
                base.completedItems = latest.totalItems
                base.totalBytes = latest.totalBytes
                base.completedBytes = latest.totalBytes
            }
            current = progress
            return cancelled
        }
        if wasCancelled { progress.cancel() }
        return progress
    }

    /// Takes the latest value on the main thread.
    func take() -> OperationProgressSnapshot? {
        lock.withLock {
            deliveryScheduled = false
            return latest
        }
    }

    private func receive(_ snapshot: OperationProgressSnapshot) {
        let schedule = lock.withLock { () -> Bool in
            latest = OperationProgressSnapshot(
                totalItems: base.totalItems + snapshot.totalItems,
                completedItems: base.completedItems + snapshot.completedItems,
                totalBytes: base.totalBytes + snapshot.totalBytes,
                completedBytes: base.completedBytes + snapshot.completedBytes,
                currentName: snapshot.currentName, isDownloading: snapshot.isDownloading)
            defer { deliveryScheduled = true }
            return !deliveryScheduled
        }
        guard schedule else { return }
        let id = self.id
        DispatchQueue.main.async {
            MainActor.assumeIsolated { FileProgressCenter.shared.deliver(id) }
        }
    }
}

/// One file operation shown in the progress window. Created when queued and finished when the work ends.
@MainActor
final class ProgressJob {
    enum Kind { case copy, move, trash, duplicate }
    enum Phase { case waiting, preparing, running }

    let kind: Kind
    let ticket = ProgressTicket()
    var itemCount: Int { didSet { changed() } }
    let sourceFolder: String
    let destinationFolder: String?
    fileprivate(set) var phase = Phase.waiting
    fileprivate(set) var snapshot: OperationProgressSnapshot?
    /// Progress fraction shown on screen. Never goes backward, even when a growing total lowers the real fraction.
    fileprivate(set) var shownFraction: Double = 0
    /// When the Core work actually started. Only work taking longer than 0.5 s shows the window.
    fileprivate(set) var runningSince: TimeInterval?
    fileprivate var samples: [(time: TimeInterval, bytes: Int64)] = []
    fileprivate var isFinished = false
    fileprivate weak var center: FileProgressCenter?

    var isCancelled: Bool { ticket.isCancelled }

    /// Closes the conflict question currently up. Set by whoever shows the question and reset to nil when it ends (P-M1).
    var cancelHandler: (() -> Void)?

    fileprivate init(kind: Kind, sources: [URL], destination: URL?) {
        self.kind = kind
        itemCount = sources.count
        let parents = Set(sources.map { Location.key($0.deletingLastPathComponent()) })
        if parents.count == 1, let first = sources.first {
            sourceFolder = Self.folderName(first.deletingLastPathComponent())
        } else {
            sourceFolder = L("multiple folders")
        }
        destinationFolder = destination.map(Self.folderName)
    }

    private static func folderName(_ url: URL) -> String {
        url.path == "/" ? "/" : FileManager.default.displayName(atPath: url.path)
    }

    /// Preparation before the Core call, such as conflict questions. This time does not count toward the 0.5 s threshold.
    func prepare() {
        phase = .preparing
        changed()
    }

    /// Starts the Core work.
    func begin() {
        phase = .running
        runningSince = ProcessInfo.processInfo.systemUptime
        changed()
    }

    /// Also closes an open conflict question with "Cancel" so the next operation in the queue continues.
    func cancel() {
        ticket.cancel()
        changed()
        let handler = cancelHandler
        cancelHandler = nil
        handler?()
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        center?.remove(self)
    }

    fileprivate func apply(_ snapshot: OperationProgressSnapshot) {
        self.snapshot = snapshot
        shownFraction = max(shownFraction, min(1, Self.fraction(snapshot)))
        let now = ProcessInfo.processInfo.systemUptime
        samples.append((now, snapshot.completedBytes))
        // Measure speed over the last 3 seconds.
        while let first = samples.first, now - first.time > 3, samples.count > 2 { samples.removeFirst() }
    }

    /// Measured in bytes, or in item count when every file is zero bytes.
    private static func fraction(_ snapshot: OperationProgressSnapshot) -> Double {
        if snapshot.totalBytes > 0 { return Double(snapshot.completedBytes) / Double(snapshot.totalBytes) }
        if snapshot.totalItems > 0 { return Double(snapshot.completedItems) / Double(snapshot.totalItems) }
        return 0
    }

    /// Bytes per second. nil until measured for more than a second.
    var bytesPerSecond: Double? {
        guard let since = runningSince, ProcessInfo.processInfo.systemUptime - since >= 1,
              let first = samples.first, let last = samples.last, last.time - first.time >= 0.5 else { return nil }
        return Double(last.bytes - first.bytes) / (last.time - first.time)
    }

    private func changed() { center?.jobChanged(self) }
}

/// File operation progress for the whole app. The window floats apart from Explorer windows and stays visible with all of them closed (R1).
@MainActor
final class FileProgressCenter {
    static let shared = FileProgressCenter()

    /// The window shows only when some operation takes longer than this.
    static let showDelay: TimeInterval = 0.5

    private(set) var jobs: [ProgressJob] = []
    /// The app will quit when the work ends (R1). Noted at the bottom of the window.
    var quitsWhenDone = false { didSet { if quitsWhenDone != oldValue { panel?.setQuitNotice(quitsWhenDone) } } }
    private var panel: ProgressPanelController?
    private var timer: Timer?
    /// The user closed the window. Don't show it again until a new operation arrives.
    private var dismissed = false

    var isPanelVisible: Bool { panel?.window?.isVisible == true }
    var panelWindow: NSWindow? { panel?.window }

    func track(_ kind: ProgressJob.Kind, sources: [URL], destination: URL? = nil) -> ProgressJob {
        let job = ProgressJob(kind: kind, sources: sources, destination: destination)
        job.center = self
        jobs.append(job)
        dismissed = false
        startTimer()
        // If the window exists, only append one row. Other rows are not redrawn (P-M2).
        panel?.insert(job)
        showIfNeeded()
        return job
    }

    fileprivate func remove(_ job: ProgressJob) {
        jobs.removeAll { $0 === job }
        panel?.remove(job)
        if jobs.isEmpty {
            timer?.invalidate()
            timer = nil
            panel?.window?.orderOut(nil)
        }
    }

    fileprivate func deliver(_ id: UUID) {
        guard let job = jobs.first(where: { $0.ticket.id == id }), let snapshot = job.ticket.take() else { return }
        job.apply(snapshot)
        jobChanged(job)
    }

    /// Updates only the changed operation's row.
    fileprivate func jobChanged(_ job: ProgressJob) {
        guard !jobs.isEmpty else { return }
        if isPanelVisible {
            panel?.refresh(job)
        } else {
            showIfNeeded()
        }
    }

    /// Whether any operation is running or waiting. Enables and disables the Window menu item.
    var hasJobs: Bool { !jobs.isEmpty }

    /// Shows the window now. Used when the work status must show at once, as after the Cmd+Q warning.
    func showNow() {
        guard !jobs.isEmpty else { return }
        dismissed = false
        present()
    }

    private var shouldShow: Bool {
        if isPanelVisible { return true }
        guard !dismissed else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        return jobs.contains { job in
            job.runningSince.map { now - $0 >= Self.showDelay } ?? false
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        // Checks the 0.5 s threshold and updates the time remaining together. deliver updates progress values separately.
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { FileProgressCenter.shared.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Only running rows have a time remaining, so only those rows are updated.
    fileprivate func tick() {
        guard !jobs.isEmpty else { return }
        if isPanelVisible {
            for job in jobs where job.phase == .running && !job.isCancelled { panel?.refresh(job) }
        } else {
            showIfNeeded()
        }
    }

    private func showIfNeeded() {
        if !isPanelVisible, shouldShow { present() }
    }

    private func present() {
        if panel == nil {
            let controller = ProgressPanelController()
            controller.onDismiss = { [weak self] in self?.dismissed = true }
            panel = controller
        }
        // Catch up all rows not updated while hidden in one go.
        panel?.sync(jobs: jobs, quitsWhenDone: quitsWhenDone)
        panel?.present()
    }
}

// MARK: - Window

/// The "File Operations" window. One row per operation. Never activates the app or steals key window status.
@MainActor
final class ProgressPanelController: NSWindowController, NSWindowDelegate {
    var onDismiss: (() -> Void)?
    private let stack = NSStackView()
    private let scroll = OverlayScrollView()
    private let footer = UI.label("", size: Theme.Font.secondary, color: Theme.secondaryText)
    private var rows: [ObjectIdentifier: ProgressRowView] = [:]
    private var placed = false
    /// Bottom edge without and with the quit notice. Swapped so the hidden notice takes no space.
    private var scrollBottom: NSLayoutConstraint!
    private var footerBottom: NSLayoutConstraint!
    /// Visible height of the row list. With many rows it stops at the window's maximum height and scrolls.
    private var scrollHeight: NSLayoutConstraint!
    /// Even if rows change several times in one event pass, the window size is measured once.
    private var resizeScheduled = false

    static let width: CGFloat = 460
    /// Maximum window height. On a short screen, at most 3/4 of the screen height (P-M2).
    static let maxHeight: CGFloat = 520
    /// Title bar height.
    private static let titleInset: CGFloat = 32

    init() {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 140),
                            styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView],
                            backing: .buffered, defer: true)
        panel.title = L("File Operations")
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        // Keep the cancel button clickable even while a conflict question is up as a standalone modal (P-M1).
        panel.worksWhenModal = true
        super.init(window: panel)
        panel.delegate = self

        let background = FillView(Theme.toolbarBackground)
        background.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = background

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = document
        footer.isHidden = true
        footer.stringValue = L("Explorer will quit when all operations finish.")
        background.addSubview(scroll)
        background.addSubview(footer)
        let clip = scroll.contentView
        scrollHeight = scroll.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            background.widthAnchor.constraint(equalToConstant: Self.width),
            // Leave room for the title bar height.
            scroll.topAnchor.constraint(equalTo: background.topAnchor, constant: Self.titleInset),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scrollHeight,
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.widthAnchor.constraint(equalTo: clip.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: Theme.Space.xs),
            footer.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: Theme.Space.l + 40),
            footer.trailingAnchor.constraint(lessThanOrEqualTo: background.trailingAnchor, constant: -Theme.Space.l),
        ])
        scrollBottom = scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -Theme.Space.xs)
        footerBottom = footer.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -Theme.Space.l)
        scrollBottom.isActive = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present() {
        guard let window else { return }
        resizeKeepingTop()
        if !placed {
            placed = true
            place(window)
        }
        // Don't make it key. If another app is in use, don't pull it above that app's windows.
        window.orderFront(nil)
    }

    /// First shown at the top center of the Explorer window that started the work, or at the top center of the screen without one.
    private func place(_ window: NSWindow) {
        let anchor = (NSApp.mainWindow ?? NSApp.keyWindow).flatMap { $0.browserTabs != nil ? $0 : nil }
        let size = window.frame.size
        if let anchor {
            let frame = anchor.frame
            window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 120))
        } else if let screen = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 160))
        }
    }

    /// Matches every row to the operation list when the window is first built or shown again after hiding.
    func sync(jobs: [ProgressJob], quitsWhenDone: Bool) {
        let ids = Set(jobs.map(ObjectIdentifier.init))
        for (id, row) in rows where !ids.contains(id) {
            row.removeFromSuperview()
            rows[id] = nil
        }
        for job in jobs {
            if let row = rows[ObjectIdentifier(job)] { row.refresh() } else { insert(job) }
        }
        updateDividers()
        updateTitle()
        setQuitNotice(quitsWhenDone)
    }

    /// Appends one operation as the bottom row. Operations arrive in queue order, so appending keeps the order right.
    func insert(_ job: ProgressJob) {
        let id = ObjectIdentifier(job)
        guard rows[id] == nil else { return }
        let row = ProgressRowView(job: job)
        row.showsDivider = !stack.arrangedSubviews.isEmpty
        rows[id] = row
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        row.refresh()
        updateTitle()
        setNeedsResize()
    }

    func remove(_ job: ProgressJob) {
        guard let row = rows.removeValue(forKey: ObjectIdentifier(job)) else { return }
        row.removeFromSuperview()
        updateDividers()
        updateTitle()
        setNeedsResize()
    }

    /// Refills one row. Remeasures the window only when the row height changed.
    func refresh(_ job: ProgressJob) {
        guard let row = rows[ObjectIdentifier(job)] else { return }
        if row.refresh() { setNeedsResize() }
    }

    func setQuitNotice(_ quitsWhenDone: Bool) {
        guard footer.isHidden == quitsWhenDone else { return }
        footer.isHidden = !quitsWhenDone
        scrollBottom.isActive = !quitsWhenDone
        footerBottom.isActive = quitsWhenDone
        setNeedsResize()
    }

    private func updateDividers() {
        for (index, view) in stack.arrangedSubviews.enumerated() {
            (view as? ProgressRowView)?.showsDivider = index > 0
        }
    }

    private func updateTitle() {
        let title = rows.count > 1 ? L("%d File Operations", rows.count) : L("File Operations")
        if window?.title != title { window?.title = title }
    }

    private func setNeedsResize() {
        guard !resizeScheduled else { return }
        resizeScheduled = true
        // Called in the common modes so the size is fixed even while a modal dialog runs.
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated {
                guard self.resizeScheduled else { return }
                self.resizeScheduled = false
                self.resizeKeepingTop()
            }
        }
    }

    /// When operation rows grow or shrink, keep the top edge and change only the height.
    /// Past the maximum height the window stops there and the row list scrolls.
    private func resizeKeepingTop() {
        guard let window, let content = window.contentView else { return }
        let rowsHeight = stack.fittingSize.height
        // Height of the title, margins and quit notice, without the row list.
        let chrome = content.fittingSize.height - scrollHeight.constant
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? Self.maxHeight
        let limit = min(Self.maxHeight, (screen * 0.75).rounded(.down))
        let listHeight = max(0, min(rowsHeight, limit - chrome))
        if abs(scrollHeight.constant - listHeight) > 0.5 { scrollHeight.constant = listHeight }
        content.layoutSubtreeIfNeeded()
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero,
                                                            size: NSSize(width: Self.width, height: chrome + listHeight)))
        guard abs(frame.height - window.frame.height) > 0.5 else { return }
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Closing it does not stop the work. It shows again when a new operation arrives.
        sender.orderOut(nil)
        onDismiss?()
        return false
    }
}

/// One operation row. Like the Windows copy dialog: title, percentage, bar, current name and amount left.
@MainActor
final class ProgressRowView: NSView {
    private let job: ProgressJob
    private let icon = NSImageView()
    private let title = UI.label("", size: Theme.Font.body)
    private let percent = UI.label("", size: 20)
    private let bar = ProgressBarView()
    private let name = UI.label("", size: Theme.Font.secondary, color: Theme.secondaryText)
    private let remaining = UI.label("", size: Theme.Font.secondary, color: Theme.secondaryText)
    private let rate = UI.label("", size: Theme.Font.secondary, color: Theme.secondaryText)
    private lazy var cancelButton: ThemedButton = {
        let button = ThemedButton(symbol: Theme.symbol("xmark", L("Cancel"), size: 11), tip: L("Cancel"),
                                  target: self, action: #selector(cancel(_:)))
        button.shape = .circle
        button.fixedSize = NSSize(width: 24, height: 24)
        return button
    }()
    var showsDivider = false { didSet { needsDisplay = true } }
    /// Constraints swapped so hiding the bar and amount-left line leaves no gap.
    private var nameBelowBar: NSLayoutConstraint!
    private var nameBelowPercent: NSLayoutConstraint!
    private var bottomBelowRemaining: NSLayoutConstraint!
    private var bottomBelowName: NSLayoutConstraint!

    init(job: ProgressJob) {
        self.job = job
        super.init(frame: .zero)
        let symbol: String
        switch job.kind {
        case .copy: symbol = "doc.on.doc"
        case .move: symbol = "arrow.right.doc.on.clipboard"
        case .trash: symbol = "trash"
        case .duplicate: symbol = "plus.square.on.square"
        }
        icon.image = Theme.symbol(symbol, nil, size: 22)
        translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = Theme.accent
        title.font = .systemFont(ofSize: Theme.Font.body, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        percent.font = .systemFont(ofSize: 20, weight: .regular)
        percent.textColor = Theme.primaryText
        bar.translatesAutoresizingMaskIntoConstraints = false
        name.lineBreakMode = .byTruncatingMiddle
        rate.alignment = .right
        for view in [icon, title, percent, bar, name, remaining, rate, cancelButton] as [NSView] { addSubview(view) }
        rate.setContentCompressionResistancePriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let l = Theme.Space.l
        let textLeading = l + 40
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: l),
            icon.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Space.m),
            icon.widthAnchor.constraint(equalToConstant: 28),
            icon.heightAnchor.constraint(equalToConstant: 28),

            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: textLeading),
            title.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Space.m),
            title.trailingAnchor.constraint(lessThanOrEqualTo: cancelButton.leadingAnchor, constant: -Theme.Space.s),
            cancelButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Space.m),
            cancelButton.centerYAnchor.constraint(equalTo: title.centerYAnchor),

            percent.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            percent.topAnchor.constraint(equalTo: title.bottomAnchor, constant: Theme.Space.xs),

            bar.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -l),
            bar.topAnchor.constraint(equalTo: percent.bottomAnchor, constant: Theme.Space.s),
            bar.heightAnchor.constraint(equalToConstant: 6),

            name.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -l),

            remaining.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            remaining.topAnchor.constraint(equalTo: name.bottomAnchor, constant: Theme.Space.xs),
            remaining.trailingAnchor.constraint(lessThanOrEqualTo: rate.leadingAnchor, constant: -Theme.Space.s),
            rate.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            rate.firstBaselineAnchor.constraint(equalTo: remaining.firstBaselineAnchor),
        ])
        nameBelowBar = name.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: Theme.Space.s)
        nameBelowPercent = name.topAnchor.constraint(equalTo: percent.bottomAnchor, constant: Theme.Space.xs)
        bottomBelowRemaining = remaining.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Space.m)
        bottomBelowName = name.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Space.m)
        nameBelowBar.isActive = true
        bottomBelowRemaining.isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard showsDivider else { return }
        Theme.divider.setFill()
        NSRect(x: Theme.Space.l, y: 0, width: bounds.width - Theme.Space.l * 2, height: 1).fill()
    }

    @objc private func cancel(_ sender: Any?) {
        job.cancel()
    }

    /// Decides whether to show the bar and amount-left line. Hiding them shrinks the row height too. true if the height changed.
    private func setLayout(bar showsBar: Bool, detail showsDetail: Bool) -> Bool {
        if bar.isHidden == showsBar { bar.isHidden = !showsBar }
        if remaining.isHidden == showsDetail { remaining.isHidden = !showsDetail }
        if rate.isHidden == showsDetail { rate.isHidden = !showsDetail }
        guard nameBelowBar.isActive != showsBar || bottomBelowRemaining.isActive != showsDetail else { return false }
        NSLayoutConstraint.deactivate([nameBelowBar, nameBelowPercent, bottomBelowRemaining, bottomBelowName])
        NSLayoutConstraint.activate([showsBar ? nameBelowBar : nameBelowPercent,
                                     showsDetail ? bottomBelowRemaining : bottomBelowName])
        return true
    }

    /// Skips setting the text when the value is the same. Setting it remeasures and redraws that field.
    private static func set(_ label: NSTextField, _ value: String) {
        if label.stringValue != value { label.stringValue = value }
    }

    /// Refills the row from the operation state. true if the row height changed.
    @discardableResult
    func refresh() -> Bool {
        let header = Self.header(kind: job.kind, items: L(count: job.itemCount), source: job.sourceFolder,
                                 destination: job.destinationFolder)
        if title.stringValue != header {
            title.stringValue = header
            title.toolTip = header
        }

        let snapshot = job.snapshot
        let fraction = job.shownFraction
        if cancelButton.isEnabled == job.isCancelled { cancelButton.isEnabled = !job.isCancelled }

        let percentText: String, nameText: String, remainingText: String, rateText: String
        let showsBar: Bool, showsDetail: Bool
        if job.isCancelled {
            let started = job.phase == .running
            percentText = started ? L("Canceling…") : L("Canceled")
            nameText = started ? L("Undoing the work done so far.") : L("Skipped without starting.")
            (remainingText, rateText) = ("", "")
            bar.fraction = fraction
            bar.isDimmed = true
            (showsBar, showsDetail) = (started, false)
        } else {
            bar.isDimmed = false
            switch job.phase {
            case .waiting, .preparing:
                percentText = job.phase == .waiting ? L("Waiting") : L("Preparing")
                nameText = job.phase == .waiting ? L("Starts when the previous operation finishes.") : L("Checking for conflicts.")
                (remainingText, rateText) = ("", "")
                bar.fraction = 0
                (showsBar, showsDetail) = (false, false)
            case .running:
                if let snapshot {
                    let done = Int((fraction * 100).rounded(.down))
                    // The drive prepares for some seconds before any byte arrives; 0% would look stuck.
                    percentText = !snapshot.isDownloading ? L("%d%% complete", done)
                        : done > 0 ? L("Downloading… %d%%", done) : L("Downloading…")
                    bar.fraction = fraction
                    nameText = snapshot.currentName.isEmpty ? " " : L("Name: %@", snapshot.currentName)
                    let items = max(0, snapshot.totalItems - snapshot.completedItems)
                    let bytes = max(0, snapshot.totalBytes - snapshot.completedBytes)
                    remainingText = L("Items remaining: %1$d (%2$@)", items, Self.size(bytes))
                    if let speed = job.bytesPerSecond, speed > 0 {
                        rateText = L("%1$@/s · %2$@", Self.size(Int64(speed)), Self.duration(Double(bytes) / speed))
                    } else {
                        // Some cloud drives report no progress, so don't promise a time.
                        rateText = snapshot.isDownloading ? "" : L("Calculating time remaining…")
                    }
                    (showsBar, showsDetail) = (true, true)
                } else {
                    percentText = L("%d%% complete", 0)
                    nameText = L("Counting items…")
                    (remainingText, rateText) = ("", "")
                    bar.fraction = 0
                    (showsBar, showsDetail) = (true, false)
                }
            }
        }
        Self.set(percent, percentText)
        Self.set(name, nameText)
        Self.set(remaining, remainingText)
        Self.set(rate, rateText)
        let label = "\(header), \(percentText)"
        if accessibilityLabel() != label { setAccessibilityLabel(label) }
        return setLayout(bar: showsBar, detail: showsDetail)
    }

    /// Row title. Word order differs across languages, so each operation kind uses a whole sentence as its key.
    static func header(kind: ProgressJob.Kind, items: String, source: String, destination: String?) -> String {
        switch kind {
        case .trash: return L("Moving %1$@ from %2$@ to the Trash", items, source)
        case .duplicate: return L("Duplicating %1$@ in %2$@", items, source)
        case .copy:
            guard let destination else { return L("Copying %1$@ from %2$@", items, source) }
            return L("Copying %1$@ from %2$@ to %3$@", items, source, destination)
        case .move:
            guard let destination else { return L("Moving %1$@ from %2$@", items, source) }
            return L("Moving %1$@ from %2$@ to %3$@", items, source, destination)
        }
    }

    /// Written in the same units as the list and status bar.
    static func size(_ bytes: Int64) -> String { Formats.humanSize(bytes) }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite else { return L("Calculating time remaining…") }
        let s = Int(seconds.rounded(.up))
        if s < 2 { return L("Almost done") }
        if s < 60 { return L("About %d seconds remaining", s) }
        if s < 3600 {
            let minutes = (s + 30) / 60
            return minutes == 1 ? L("About 1 minute remaining") : L("About %d minutes remaining", minutes)
        }
        return L("About %1$d hr %2$d min remaining", s / 3600, (s % 3600) / 60)
    }
}

/// Rounded progress bar. The filled part is accent; the track is a gray a little darker than divider.
@MainActor
final class ProgressBarView: NSView {
    var fraction: Double = 0 { didSet { if fraction != oldValue { needsDisplay = true; updateValue() } } }
    var isDimmed = false { didSet { if isDimmed != oldValue { needsDisplay = true } } }

    private static let track = Theme.dynamic(light: NSColor(white: 0, alpha: 0.10), dark: NSColor(white: 1, alpha: 0.14))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        updateValue()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func updateValue() { setAccessibilityValue(Int(fraction * 100)) }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        Self.track.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        let width = bounds.width * min(1, max(0, fraction))
        guard width > 0 else { return }
        let fill = NSRect(x: 0, y: 0, width: max(width, bounds.height), height: bounds.height)
        (isDimmed ? Theme.secondaryText : Theme.accent).setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }
}

#if DEBUG
extension ProgressJob {
    /// Lets the harness feed progress values without Core.
    func debugApply(_ snapshot: OperationProgressSnapshot) { apply(snapshot) }
}

extension FileProgressCenter {
    /// Handles one progress value as if it arrived from the background.
    func debugDeliver(_ job: ProgressJob, _ snapshot: OperationProgressSnapshot) {
        job.apply(snapshot)
        jobChanged(job)
    }

    /// One 0.25 s timer tick.
    func debugTick() { tick() }

    var debugPanel: ProgressPanelController? { panel }
}

extension ProgressRowView {
    /// Presses the row's cancel button.
    func debugPressCancel() { cancelButton.performClick(nil) }
}

extension ProgressPanelController {
    /// Operation rows. The harness checks their count and height.
    var debugRows: [NSView] { stack.arrangedSubviews }
    var debugScrollView: NSScrollView { scroll }

    /// Does the deferred window resize now, so measurements include that time.
    func debugFlushResize() {
        guard resizeScheduled else { return }
        resizeScheduled = false
        resizeKeepingTop()
    }
}
#endif
