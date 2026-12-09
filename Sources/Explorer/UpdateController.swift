import AppKit
import ExplorerCore

/// New version notice. Checks the latest GitHub release once a day and tells the user about a new version.
/// If the release has a zip and checksum for this Mac and the app location is writable, downloads it, swaps it in and reopens (Updater).
/// Otherwise opens the release page.
@MainActor
final class UpdateController: NSObject {
    static let shared = UpdateController()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let automatic = "updateCheckAutomatically"
        static let lastCheck = "updateLastCheck"
        static let skipped = "updateSkippedVersion"
    }
    private var isChecking = false
    /// The update in progress, held until it ends.
    private var updater: Updater?
    /// Notice deferred because a file operation was running or another dialog was up.
    private var pending: (release: UpdateCheck.Release, current: String)?

    var checksAutomatically: Bool {
        get { defaults.object(forKey: Key.automatic) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.automatic) }
    }

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Called at app launch. Does nothing if turned off or if a day has not passed.
    func checkInBackgroundIfDue() {
        #if DEBUG
        // For checking: with EXPLORER_UPDATE_NOW set, update straight to the latest release without asking (debug builds only).
        if ProcessInfo.processInfo.environment["EXPLORER_UPDATE_NOW"] != nil {
            Task { @MainActor in
                guard let release = await UpdateCheck.fetchLatest(currentVersion: currentVersion),
                      let installer = Updater(release: release) else { return }
                updater = installer
                installer.start()
            }
            return
        }
        #endif
        guard checksAutomatically,
              UpdateCheck.isDue(lastCheck: defaults.object(forKey: Key.lastCheck) as? Date) else { return }
        check(userInitiated: false)
    }

    @objc func checkForUpdates(_ sender: Any?) {
        check(userInitiated: true)
    }

    @objc func toggleAutomaticChecks(_ sender: Any?) {
        checksAutomatically.toggle()
    }

    private func check(userInitiated: Bool) {
        guard !isChecking else { return }
        isChecking = true
        let current = currentVersion
        Task { @MainActor in
            let release = await UpdateCheck.fetchLatest(currentVersion: current)
            isChecking = false
            if release != nil { defaults.set(Date(), forKey: Key.lastCheck) }
            present(release, current: current, userInitiated: userInitiated)
        }
    }

    private func present(_ release: UpdateCheck.Release?, current: String, userInitiated: Bool) {
        guard let release else {
            // If an automatic check fails, move on quietly. The next launch checks again.
            if userInitiated { inform(L("Can’t check for updates."), L("Check your internet connection and try again.")) }
            return
        }
        guard UpdateCheck.isNewer(release.version, than: current) else {
            if userInitiated { inform(L("You’re up to date."), L("Explorer %@ is the latest version.", current)) }
            return
        }
        if !userInitiated {
            // If automatic checks were turned off while waiting, don't notify.
            guard checksAutomatically else { return }
            // Skipped versions are hidden only from automatic checks. A manual check shows them again.
            if defaults.string(forKey: Key.skipped) == release.version { return }
            // A modal alert during a file operation would block canceling in the progress window and answering conflict questions. Show it after.
            if AppState.shared.operations.isBusy || NSApp.modalWindow != nil {
                pending = (release, current)
                return
            }
        }
        offer(release, current: current)
    }

    /// Called when file operations finish. Shows a deferred notice now, if any.
    func showPendingIfAny() {
        guard let pending, checksAutomatically, !AppState.shared.operations.isBusy, NSApp.modalWindow == nil else { return }
        self.pending = nil
        offer(pending.release, current: pending.current)
    }

    private func offer(_ release: UpdateCheck.Release, current: String) {
        let installer = UpdateCheck.canReplaceApp(at: Bundle.main.bundlePath) ? Updater(release: release) : nil
        let alert = NSAlert()
        alert.messageText = L("A new version of Explorer is available.")
        var info = L("Explorer %1$@ is available. You have %2$@.", release.version, current)
        if installer != nil { info += "\n\n" + L("Explorer will relaunch after the update.") }
        alert.informativeText = info
        alert.addButton(withTitle: installer != nil ? L("Install and Relaunch") : L("Download"))
        alert.addButton(withTitle: L("Later"))
        alert.addButton(withTitle: L("Skip This Version"))
        alert.buttons[1].keyEquivalent = "\u{1b}"
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let installer {
                updater = installer
                installer.onFinish = { [weak self] in self?.updater = nil }
                installer.start()
            } else {
                NSWorkspace.shared.open(release.pageURL)
            }
        case .alertThirdButtonReturn:
            defaults.set(release.version, forKey: Key.skipped)
        default:
            break
        }
    }

    private func inform(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }
}

extension UpdateController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleAutomaticChecks(_:)) {
            menuItem.state = checksAutomatically ? .on : .off
        }
        if menuItem.action == #selector(checkForUpdates(_:)) { return !isChecking && updater == nil }
        return true
    }
}
