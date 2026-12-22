import AppKit
import ExplorerCore
import Quartz

/// Space-bar Quick Look with the shared system panel, as in Finder.
/// The panel is created on first use only. Until then this costs nothing.
extension BrowserViewController {
    @objc func quickLook(_ sender: Any?) {
        if let panel = visibleQuickLookPanel {
            if !downloadForQuickLook() { panel.orderOut(nil) }
            return
        }
        refreshQuickLookEntries()
        guard !isThisMac, !quickLookEntries.isEmpty else { NSSound.beep(); return }
        downloadForQuickLook()
        QLPreviewPanel.shared()?.makeKeyAndOrderFront(nil)
    }

    /// The panel if it is open and shows this tab's selection. Does not create the panel.
    private var visibleQuickLookPanel: QLPreviewPanel? {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible,
              (panel.currentController as AnyObject?) === self else { return nil }
        return panel
    }

    /// What the panel shows for the selection: the files on this Mac, or stand-ins if every selected file is online only.
    /// The panel downloads any online-only file it is given, so moving through a folder must never hand it one.
    private func refreshQuickLookEntries() {
        var local: [FileItem] = [], online: [FileItem] = []
        for item in fileList.selectedItems {
            if CloudStatusReader.isPlaceholderFile(item.url) { online.append(item) }
            else if CloudStatusReader.status(of: item.url)?.state != .onlineOnly { local.append(item) }
        }
        guard local.isEmpty else { quickLookEntries = local.map { $0.url as NSURL }; return }
        let current = quickLookEntries.compactMap { $0 as? QuickLookStandIn }
        quickLookEntries = online.compactMap { item in
            let downloading = quickLookDownloads.contains(item.url)
            return current.first { $0.fileURL == item.url && $0.isDownloading == downloading }
                ?? QuickLookStandIn(item.url, isDownloading: downloading)
        }
    }

    /// Follows selection changes while the panel is open.
    func updateQuickLook() {
        guard let panel = visibleQuickLookPanel else { return }
        refreshQuickLookEntries()
        if quickLookEntries.isEmpty { panel.orderOut(nil); return }
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
    }

    /// Downloads the online-only files shown as stand-ins; their previews replace the stand-ins when done.
    /// false if there is nothing to start: files on this Mac, or already downloading.
    @discardableResult
    private func downloadForQuickLook() -> Bool {
        let urls = quickLookEntries.compactMap { $0 as? QuickLookStandIn }.filter { !$0.isDownloading }.map(\.fileURL)
        guard !urls.isEmpty else { return false }
        quickLookDownloads.formUnion(urls)
        refreshQuickLookEntries()
        updateQuickLook()
        Task { [weak self] in
            guard let failures = await self?.downloadOnlineFiles(urls), let self else { return }
            // "Free Up Space" meanwhile drops the file; its failure is not worth reporting.
            let wanted = failures.filter { self.quickLookDownloads.contains($0.url) }
            self.quickLookDownloads.subtract(urls)
            guard !self.isClosed else { return }
            self.updateQuickLook()
            self.reportCloudFailures(wanted, title: L("Some items couldn’t be downloaded."))
        }
        return true
    }

    // MARK: Panel control (QLPreviewPanelController, found through the responder chain)

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        !isThisMac
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        refreshQuickLookEntries()
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        // Hiding the shared panel keeps the last preview loaded, and with it the preview extension and its WebKit
        // processes. Show nothing first so the system can end them.
        quickLookEntries = []
        panel.reloadData()
        panel.dataSource = nil
        panel.delegate = nil
    }
}

extension BrowserViewController: @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        quickLookEntries.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        index < quickLookEntries.count ? quickLookEntries[index] : nil
    }

    /// ↑ and ↓ move the list selection, and so do ← and → when one item is shown. Space closes the panel, or downloads an online-only file.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard let event, event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 125, 126:
            break
        case 123, 124:
            guard quickLookEntries.count <= 1 else { return false }
        case 49:
            guard flags.isEmpty else { return false }
            quickLook(nil)
            return true
        default:
            return false
        }
        fileList.activeView.keyDown(with: event)
        return true
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let url = (item as? QuickLookStandIn)?.fileURL ?? item?.previewItemURL, let icon = fileList.iconView(for: url), let window = icon.window
        else { return .zero }
        return window.convertToScreen(icon.convert(icon.bounds, to: nil))
    }

    func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: QLPreviewItem!,
                      contentRect: UnsafeMutablePointer<NSRect>!) -> Any! {
        guard let url = (item as? QuickLookStandIn)?.fileURL ?? item?.previewItemURL else { return nil }
        return fileList.iconView(for: url)?.image
    }
}

/// Shown in place of an online-only file: its icon, name and what Space does. The panel can only show files,
/// and spins forever without one, so this is a small picture in the temporary folder, deleted with this object.
@MainActor
final class QuickLookStandIn: NSObject, @preconcurrency QLPreviewItem {
    let fileURL: URL
    let isDownloading: Bool
    private let picture: TemporaryPicture

    var previewItemURL: URL! { picture.url }
    var previewItemTitle: String! { fileURL.lastPathComponent }

    init?(_ fileURL: URL, isDownloading: Bool) {
        let message = isDownloading ? L("Downloading…")
            : L("This file is only available online.") + "\n" + L("Press Space to download and preview it.")
        guard let data = Self.draw(fileURL, message: message), let picture = TemporaryPicture(data) else { return nil }
        self.fileURL = fileURL
        self.isDownloading = isDownloading
        self.picture = picture
    }

    private static func draw(_ url: URL, message: String) -> Data? {
        let size = NSSize(width: 480, height: 280)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            Theme.contentBackground.setFill()
            NSRect(origin: .zero, size: size).fill()
            NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: (size.width - 96) / 2, y: 148, width: 96, height: 96))
            func text(_ string: String, _ font: NSFont, _ color: NSColor, y: CGFloat, height: CGFloat, _ mode: NSLineBreakMode) {
                let style = NSMutableParagraphStyle()
                style.alignment = .center
                style.lineBreakMode = mode
                (string as NSString).draw(in: NSRect(x: 24, y: y, width: size.width - 48, height: height),
                                          withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            }
            text(url.lastPathComponent, .systemFont(ofSize: 15, weight: .semibold), Theme.primaryText, y: 108, height: 22, .byTruncatingMiddle)
            text(message, .systemFont(ofSize: 13), Theme.secondaryText, y: 30, height: 68, .byWordWrapping)
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    private final class TemporaryPicture {
        /// Emptied on first use: quitting with the panel open leaves the last picture behind.
        private static let folder: URL = {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Explorer-QuickLook", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }()

        let url = folder.appendingPathComponent(UUID().uuidString + ".png")
        init?(_ data: Data) { do { try data.write(to: url) } catch { return nil } }
        deinit { try? FileManager.default.removeItem(at: url) }
    }
}
