import AppKit
import ExplorerCore
import Quartz

/// Space-bar Quick Look with the shared system panel, as in Finder.
/// The panel is created on first use only. Until then this costs nothing.
extension BrowserViewController {
    @objc func quickLook(_ sender: Any?) {
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
           (panel.currentController as AnyObject?) === self {
            panel.orderOut(nil)
            return
        }
        guard !isThisMac, !fileList.selectedURLs.isEmpty else { NSSound.beep(); return }
        QLPreviewPanel.shared()?.makeKeyAndOrderFront(nil)
    }

    /// Follows selection changes while the panel is open. Does not create the panel.
    /// As in Finder, online-only files are shown too: the panel spins, downloads the file and then shows it.
    func updateQuickLook() {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
              (panel.currentController as AnyObject?) === self else { return }
        let urls = fileList.selectedURLs
        if urls.isEmpty { panel.orderOut(nil); return }
        // The list rereads itself during a download. Loading the same file again would start it over.
        if urls == quickLookURLs, urls == [quickLookDownload], CloudStatusReader.isPlaceholderFile(urls[0]) { return }
        quickLookURLs = urls
        trackQuickLookDownload()
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
    }

    // MARK: Panel control (QLPreviewPanelController, found through the responder chain)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        !isThisMac
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        quickLookURLs = fileList.selectedURLs
        trackQuickLookDownload()
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        // Hiding the shared panel keeps the last preview loaded, and with it the preview extension and its WebKit
        // processes. Show nothing first so the system can end them.
        quickLookURLs = []
        trackQuickLookDownload()
        panel.reloadData()
        panel.dataSource = nil
        panel.delegate = nil
    }
}

extension BrowserViewController: @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        quickLookURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        index < quickLookURLs.count ? quickLookURLs[index] as NSURL : nil
    }

    /// ↑ and ↓ move the list selection, and so do ← and → when one item is shown. Space closes the panel.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 125, 126:
            break
        case 123, 124:
            guard quickLookURLs.count <= 1 else { return false }
        case 49:
            guard flags.isEmpty else { return false }
            panel.orderOut(nil)
            return true
        default:
            return false
        }
        fileList.activeView.keyDown(with: event)
        return true
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let url = item?.previewItemURL, let icon = fileList.iconView(for: url), let window = icon.window
        else { return .zero }
        return window.convertToScreen(icon.convert(icon.bounds, to: nil))
    }

    func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: QLPreviewItem!,
                      contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        guard let url = item?.previewItemURL else { return nil }
        return fileList.iconView(for: url)?.image
    }
}
