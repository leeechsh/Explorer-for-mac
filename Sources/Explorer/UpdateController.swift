import AppKit
import ExplorerCore

/// 새 버전 알림. 하루 한 번 GitHub 최신 릴리스를 확인하고, 새 버전이 있으면 알린다.
/// 설치는 하지 않는다. 릴리스 페이지를 열거나 Homebrew 명령을 안내한다.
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
        let homebrew = UpdateCheck.isHomebrewInstall()
        let alert = NSAlert()
        alert.messageText = L("새 버전의 탐색기가 있습니다.")
        var info = L("탐색기 %1$@ 을(를) 사용할 수 있습니다. 지금 버전은 %2$@ 입니다.", release.version, current)
        if homebrew { info += "\n\n" + L("Homebrew 로 설치했다면 터미널에서 업데이트하세요.") + "\n" + UpdateCheck.homebrewCommand }
        alert.informativeText = info
        alert.addButton(withTitle: homebrew ? L("명령 복사") : L("내려받기"))
        alert.addButton(withTitle: L("나중에"))
        alert.addButton(withTitle: L("이 버전 건너뛰기"))
        alert.buttons[1].keyEquivalent = "\u{1b}"
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if homebrew {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(UpdateCheck.homebrewCommand, forType: .string)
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
        if menuItem.action == #selector(checkForUpdates(_:)) { return !isChecking }
        return true
    }
}
