import AppKit
import ExplorerCore
import Quartz

/// V7 미리 보기 창 (QuickLook).
@MainActor
final class PreviewPane: FillView {
    private let previewView: QLPreviewView = QLPreviewView(frame: .zero, style: .normal)
    private let placeholder = UI.label(L("미리 볼 파일을 선택하세요."), color: Theme.secondaryText)
    /// 온라인 전용 파일은 미리 보기가 파일 전체를 내려받는다. 선택만으로 내려받지 않도록 버튼으로 묻는다.
    private lazy var downloadButton = NSButton(title: L("다운로드하여 미리 보기"), target: self,
                                               action: #selector(downloadAndPreview(_:)))
    private var currentURL: URL?

    init() {
        super.init(Theme.contentBackground)
        UI.pin(previewView, to: self)
        previewView.autostarts = true
        placeholder.alignment = .center
        addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
            placeholder.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -20),
        ])
        downloadButton.bezelStyle = .rounded
        downloadButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(downloadButton)
        NSLayoutConstraint.activate([
            downloadButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            downloadButton.topAnchor.constraint(equalTo: placeholder.bottomAnchor, constant: 12),
        ])
        show(nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ item: FileItem?) {
        guard let item, !item.isNavigable else {
            currentURL = nil
            previewView.previewItem = nil
            previewView.isHidden = true
            placeholder.isHidden = false
            downloadButton.isHidden = true
            placeholder.stringValue = item == nil ? L("미리 볼 파일을 선택하세요.") : L("폴더는 미리 볼 수 없습니다.")
            return
        }
        guard currentURL != item.url else { return }
        currentURL = item.url
        if CloudStatusReader.status(of: item.url)?.state == .onlineOnly {
            previewView.previewItem = nil
            previewView.isHidden = true
            placeholder.isHidden = false
            placeholder.stringValue = L("이 파일은 온라인에서만 사용할 수 있습니다.")
            downloadButton.isHidden = false
            return
        }
        startPreview(item.url)
    }

    private func startPreview(_ url: URL) {
        previewView.isHidden = false
        placeholder.isHidden = true
        downloadButton.isHidden = true
        previewView.previewItem = url as NSURL
    }

    @objc private func downloadAndPreview(_ sender: Any?) {
        guard let url = currentURL else { return }
        startPreview(url)
    }
}
