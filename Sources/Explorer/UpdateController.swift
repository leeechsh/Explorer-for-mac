import AppKit
import ExplorerCore

/// 새 버전 알림. 하루 한 번 GitHub 최신 릴리스를 확인하고, 새 버전이 있으면 알린다.
/// 릴리스에 이 Mac 용 zip 과 체크섬이 있고 앱 위치에 쓸 수 있으면 받아서 바꿔 끼우고 다시 연다 (Updater).
/// 그럴 수 없으면 릴리스 페이지를 연다.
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
    /// 진행 중인 업데이트. 끝날 때까지 붙잡아 둔다.
    private var updater: Updater?
    /// 파일 작업 중이거나 다른 대화상자가 떠 있어 미뤄 둔 알림.
    private var pending: (release: UpdateCheck.Release, current: String)?

    var checksAutomatically: Bool {
        get { defaults.object(forKey: Key.automatic) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.automatic) }
    }

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// 앱 시작 때 부른다. 꺼져 있거나 하루가 안 지났으면 아무것도 하지 않는다.
    func checkInBackgroundIfDue() {
        #if DEBUG
        // 확인용: EXPLORER_UPDATE_NOW 가 있으면 묻지 않고 최신 릴리스로 바로 업데이트한다 (디버그 빌드만).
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
            // 자동 확인이 실패하면 조용히 넘어간다. 다음 실행 때 다시 확인한다.
            if userInitiated { inform(L("업데이트를 확인할 수 없습니다."), L("인터넷 연결을 확인한 뒤 다시 시도하세요.")) }
            return
        }
        guard UpdateCheck.isNewer(release.version, than: current) else {
            if userInitiated { inform(L("최신 버전을 사용하고 있습니다."), L("탐색기 %@ 이(가) 최신 버전입니다.", current)) }
            return
        }
        if !userInitiated {
            // 기다리는 사이 자동 확인을 껐으면 알리지 않는다.
            guard checksAutomatically else { return }
            // 건너뛴 버전은 자동 확인에서만 숨긴다. 직접 확인하면 다시 보여 준다.
            if defaults.string(forKey: Key.skipped) == release.version { return }
            // 파일 작업 중에 모달 알림을 띄우면 진행률 창의 취소나 충돌 질문에 답할 수 없다. 끝난 뒤에 보인다.
            if AppState.shared.operations.isBusy || NSApp.modalWindow != nil {
                pending = (release, current)
                return
            }
        }
        offer(release, current: current)
    }

    /// 파일 작업이 끝났을 때 부른다. 미뤄 둔 알림이 있으면 지금 보인다.
    func showPendingIfAny() {
        guard let pending, checksAutomatically, !AppState.shared.operations.isBusy, NSApp.modalWindow == nil else { return }
        self.pending = nil
        offer(pending.release, current: pending.current)
    }

    private func offer(_ release: UpdateCheck.Release, current: String) {
        let installer = UpdateCheck.canReplaceApp(at: Bundle.main.bundlePath) ? Updater(release: release) : nil
        let alert = NSAlert()
        alert.messageText = L("새 버전의 탐색기가 있습니다.")
        var info = L("탐색기 %1$@ 을(를) 사용할 수 있습니다. 지금 버전은 %2$@ 입니다.", release.version, current)
        if installer != nil { info += "\n\n" + L("업데이트한 뒤 탐색기가 다시 시작됩니다.") }
        alert.informativeText = info
        alert.addButton(withTitle: installer != nil ? L("업데이트하고 다시 시작") : L("내려받기"))
        alert.addButton(withTitle: L("나중에"))
        alert.addButton(withTitle: L("이 버전 건너뛰기"))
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
        alert.addButton(withTitle: L("확인"))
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
