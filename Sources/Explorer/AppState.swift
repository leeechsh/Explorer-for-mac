import AppKit
import ExplorerCore

/// Settings, cut state, undo history and Quick access shared by every window.
@MainActor
final class AppState {
    static let shared = AppState()

    static let settingsChanged = Notification.Name("Explorer.settingsChanged")
    static let clipboardChanged = Notification.Name("Explorer.clipboardChanged")
    static let pinsChanged = Notification.Name("Explorer.pinsChanged")
    static let volumesChanged = Notification.Name("Explorer.volumesChanged")
    /// A file operation finished. userInfo["folders"] holds the changed folders [URL]; without it everything is reread.
    static let filesChanged = Notification.Name("Explorer.filesChanged")

    private let defaults = UserDefaults.standard

    /// V4 show hidden items.
    var showHidden: Bool {
        didSet { defaults.set(showHidden, forKey: "showHidden"); post(Self.settingsChanged) }
    }

    /// V5 show file extensions. On by default.
    var showExtensions: Bool {
        didSet { defaults.set(showExtensions, forKey: "showExtensions"); post(Self.settingsChanged) }
    }

    /// Appearance theme. Chosen and saved from View > Theme (DESIGN §6).
    enum ThemeMode: Int, CaseIterable {
        case system, light, dark

        var title: String {
            switch self {
            case .system: return L("System")
            case .light: return L("Light")
            case .dark: return L("Dark")
            }
        }
    }

    var theme: ThemeMode {
        didSet { defaults.set(theme.rawValue, forKey: "theme"); applyTheme() }
    }

    func applyTheme() {
        switch theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    /// F2 cut state. ClipboardBridge syncs it with the system pasteboard.
    var clipboard = FileClipboard()
    /// Pasteboard changeCount when the cut was recorded. If it differs, another app changed the pasteboard.
    var clipboardChangeCount = -1

    private(set) var undoStack: [FileOperationRecord] = []
    private(set) var redoStack: [FileOperationRecord] = []

    /// Runs file operations, undo and redo from every window one after another.
    let operations = SerialOperationQueue()

    /// N7 folders pinned to Quick access.
    lazy var pins = PinnedFolderStore(storageURL: Self.supportDirectory.appendingPathComponent("pinned.json"))

    private init() {
        showHidden = defaults.bool(forKey: "showHidden")
        showExtensions = defaults.object(forKey: "showExtensions") as? Bool ?? true
        theme = ThemeMode(rawValue: defaults.integer(forKey: "theme")) ?? .system
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                     NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self, selector: #selector(volumesDidChange(_:)), name: name, object: nil)
        }
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Explorer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: Undo (F7)

    func pushUndo(_ record: FileOperationRecord?) {
        guard let record else { return }
        undoStack.append(record)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// Moves the record only after the undo succeeds. Only called inside the queue, so the top record is unchanged.
    func completeUndo(redo: FileOperationRecord?) {
        guard !undoStack.isEmpty else { return }
        undoStack.removeLast()
        if let redo { redoStack.append(redo) }
    }

    /// A redo result goes onto the undo side without clearing the redo history.
    func completeRedo(undo: FileOperationRecord?) {
        guard !redoStack.isEmpty else { return }
        redoStack.removeLast()
        if let undo { undoStack.append(undo) }
    }

    /// Called just before a normal quit. All undo records go away, so the hidden backups they hold are deleted too.
    /// Not during the session, because another record may reuse the same backup.
    func discardAllBackups() {
        for record in undoStack + redoStack {
            _ = try? FileOperations.discardBackups(for: record)
        }
        undoStack.removeAll()
        redoStack.removeAll()
    }

    /// Reclaims copy staging left by a crash and completed backups older than a day.
    nonisolated static func cleanupStaleArtifactsInBackground() {
        DispatchQueue.global(qos: .utility).async {
            _ = try? FileOperations.cleanupStaleArtifacts(olderThan: Date().addingTimeInterval(-86_400))
        }
    }

    // MARK: Quick access

    func togglePin(_ url: URL) {
        if pins.isPinned(url) { pins.unpin(url) } else { pins.pin(url) }
        post(Self.pinsChanged)
    }

    /// Pins a folder at position in Quick access. An already pinned folder moves to that position.
    func pin(_ urls: [URL], at position: Int) {
        var target = max(0, position)
        for url in urls {
            if let from = pins.folders.firstIndex(where: { Location.same($0, url) }) {
                // Removing an earlier item shifts the later positions up by one.
                if from < target { target -= 1 }
                pins.move(from: from, to: min(target, pins.folders.count - 1))
            } else {
                pins.pin(url)
                pins.move(from: pins.folders.count - 1, to: min(target, pins.folders.count - 1))
            }
            target += 1
        }
        post(Self.pinsChanged)
    }

    func post(_ name: Notification.Name, userInfo: [AnyHashable: Any]? = nil) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
    }

    @objc private func volumesDidChange(_ note: Notification) {
        post(Self.volumesChanged)
    }
}

/// Queue that starts each operation only after the previous one ends. Operations start on the MainActor and send heavy work to the background themselves.
/// Operations that depend on an earlier result (the record stack), such as undo, keep their order too.
/// Counts running and waiting operations so quitting does not cut them off (R1).
@MainActor
final class SerialOperationQueue {
    private var tail: Task<Void, Never>?
    /// Number of operations running or waiting their turn.
    private(set) var pendingCount = 0
    /// Called when the last operation ends and the queue is empty.
    var onIdle: (() -> Void)?

    var isBusy: Bool { pendingCount > 0 }

    func run<T: Sendable>(_ job: @escaping @MainActor () async -> T) async -> T {
        let previous = tail
        pendingCount += 1
        let task = Task { @MainActor () -> T in
            await previous?.value
            return await job()
        }
        tail = Task { @MainActor [weak self] in
            _ = await task.value
            guard let self else { return }
            self.pendingCount -= 1
            guard self.pendingCount == 0 else { return }
            // Defer once so the waiting side's follow-up (list refresh and so on) runs first.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if self.pendingCount == 0 { self.onIdle?() }
                }
            }
        }
        return await task.value
    }
}
