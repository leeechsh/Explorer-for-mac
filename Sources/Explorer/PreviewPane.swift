import AppKit
import ExplorerCore
import Quartz

/// V7 preview pane (QuickLook).
@MainActor
final class PreviewPane: FillView {
    private let previewView: QLPreviewView = QLPreviewView(frame: .zero, style: .normal)
    private let placeholder = UI.label(L("Select a file to preview."), color: Theme.secondaryText)
    /// Previewing an online-only file downloads all of it. Ask with a button so selecting alone does not download.
    private lazy var downloadButton = NSButton(title: L("Download and Preview"), target: self,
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
            placeholder.stringValue = item == nil ? L("Select a file to preview.") : L("Folders can’t be previewed.")
            return
        }
        guard currentURL != item.url else { return }
        currentURL = item.url
        if CloudStatusReader.status(of: item.url)?.state == .onlineOnly {
            previewView.previewItem = nil
            previewView.isHidden = true
            placeholder.isHidden = false
            placeholder.stringValue = L("This file is only available online.")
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
