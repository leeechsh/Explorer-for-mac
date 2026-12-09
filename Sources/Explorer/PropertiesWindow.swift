import AppKit
import ExplorerCore

/// F13 properties window. Folder size is computed recursively in the background.
@MainActor
final class PropertiesWindowController: NSWindowController, NSWindowDelegate {
    private static var openControllers: [PropertiesWindowController] = []

    static func show(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        let controller = PropertiesWindowController(urls: urls)
        openControllers.append(controller)
        controller.window?.center()
        controller.showWindow(nil)
    }

    private let urls: [URL]
    private let token = CancelToken()
    private let sizeValue = UI.label(L("Calculating…"))
    private let containsValue = UI.label(L("Calculating…"))

    private init(urls: [URL]) {
        self.urls = urls
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 320),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self
        build(in: panel)
        calculate()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build(in panel: NSPanel) {
        let items = urls.compactMap { try? FileItem.load($0) }
        let single = urls.count == 1 ? items.first : nil
        let title = single?.name ?? L(count: urls.count)
        panel.title = L("%@ Properties", title)

        let icon = NSImageView(image: IconCache.shared.icon(for: urls[0], side: 40))
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 40).isActive = true
        let nameField = NSTextField(string: title)
        nameField.isEditable = false
        nameField.isSelectable = true
        nameField.translatesAutoresizingMaskIntoConstraints = false

        var rows: [[NSView]] = [[icon, nameField]]
        let kinds = Set(items.map(\.typeDescription))
        rows.append([caption(L("Type:")), value(kinds.count == 1 ? kinds.first! : L("Multiple types"))])
        let parents = Set(urls.map { $0.deletingLastPathComponent().path })
        rows.append([caption(L("Location:")), value(parents.count == 1 ? parents.first! : L("Multiple locations"), selectable: true)])
        rows.append([caption(L("Size:")), sizeValue])
        if items.contains(where: \.isNavigable) || urls.count > 1 {
            rows.append([caption(L("Contains:")), containsValue])
        }
        if let single {
            rows.append([caption(L("Created:")), value(single.dateCreated.map { Formats.longDate.string(from: $0) } ?? "")])
            rows.append([caption(L("Modified:")), value(single.dateModified.map { Formats.longDate.string(from: $0) } ?? "")])
            var attributes: [String] = []
            if single.isHidden { attributes.append(L("Hidden")) }
            if single.isSymlink { attributes.append(L("Shortcut (symbolic link)")) }
            if !FileManager.default.isWritableFile(atPath: single.url.path) { attributes.append(L("Read-only")) }
            if !attributes.isEmpty { rows.append([caption(L("Attributes:")), value(attributes.joined(separator: ", "))]) }
            if let status = CloudStatusReader.status(of: single.url) {
                rows.append([caption(L("Status:")), value(CloudStatusStyle.description(status))])
            }
        }

        let grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.row(at: 0).yPlacement = .center
        grid.row(at: 0).bottomPadding = 8
        grid.translatesAutoresizingMaskIntoConstraints = false

        let ok = NSButton(title: L("OK"), target: self, action: #selector(closeWindow(_:)))
        ok.keyEquivalent = "\r"
        ok.translatesAutoresizingMaskIntoConstraints = false

        guard let content = panel.contentView else { return }
        content.addSubview(grid)
        content.addSubview(ok)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            nameField.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
            ok.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            ok.topAnchor.constraint(greaterThanOrEqualTo: grid.bottomAnchor, constant: 20),
            ok.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
    }

    private func caption(_ text: String) -> NSTextField {
        UI.label(text, color: .secondaryLabelColor)
    }

    private func value(_ text: String, selectable: Bool = false) -> NSTextField {
        let field = UI.label(text)
        field.isSelectable = selectable
        field.lineBreakMode = .byTruncatingMiddle
        field.toolTip = text
        field.widthAnchor.constraint(lessThanOrEqualToConstant: 300).isActive = true
        return field
    }

    private func calculate() {
        let urls = urls
        let token = token
        Task { [weak self] in
            let stats = await Task.detached(priority: .utility) {
                FolderSizeCalculator.stats(for: urls, isCancelled: { token.isCancelled })
            }.value
            guard let self, !token.isCancelled else { return }
            self.sizeValue.stringValue = L("%1$@ (%2$@ bytes)", Formats.humanSize(stats.totalBytes), Formats.bytes(stats.totalBytes))
            self.containsValue.stringValue = L("Files: %1$@, folders: %2$@", Formats.bytes(Int64(stats.fileCount)), Formats.bytes(Int64(stats.folderCount)))
        }
    }

    @objc private func closeWindow(_ sender: Any?) {
        window?.performClose(sender)
    }

    func windowWillClose(_ notification: Notification) {
        token.cancel()
        Self.openControllers.removeAll { $0 === self }
    }
}
