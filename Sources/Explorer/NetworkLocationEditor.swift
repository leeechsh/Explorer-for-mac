import AppKit
import ExplorerCore

/// Window for adding or editing a network location. Fields that only apply to one kind are hidden for the others.
/// A connected location keeps its connection settings locked until it is disconnected; its name and group can change.
@MainActor
final class NetworkLocationEditor: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    private static var open: [NetworkLocationEditor] = []

    /// Shows the editor for a saved location, or for a new one. A location already being edited is brought forward.
    static func show(editing share: NetworkShare?) {
        if let share, let existing = open.first(where: { $0.original?.id == share.id }) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let editor = NetworkLocationEditor(share)
        open.append(editor)
        editor.window?.center()
        editor.showWindow(nil)
    }

    private let original: NetworkShare?
    private let nameField = NSTextField()
    private let kindPopup = NSPopUpButton()
    private let hostField = NSTextField()
    private let portField = NSTextField()
    private let userField = NSTextField()
    private let remoteField = NSTextField()
    private let localField = NSTextField()
    private let groupField = NSTextField()
    private let keyField = NSTextField()
    private let readOnlyBox = NSButton(checkboxWithTitle: L("Read-only"), target: nil, action: nil)
    private let followBox = NSButton(checkboxWithTitle: L("Follow symbolic links on the server"), target: nil, action: nil)
    private let fskitBox = NSButton(checkboxWithTitle: L("Use macFUSE’s FSKit back end"), target: nil, action: nil)
    private let note = UI.label("", size: Theme.Font.secondary, color: Theme.secondaryText)
    private let errorLabel = UI.label("", size: Theme.Font.secondary, color: .systemRed)
    private var grid: NSGridView!
    private var chooseButtons: [NSButton] = []
    private var userRow = 0, keyRow = 0, sshOptionsRow = 0
    /// The local folder follows the name until the user types one.
    private var localEdited: Bool

    private var kind: NetworkShare.Kind { NetworkShare.Kind.allCases[max(0, kindPopup.indexOfSelectedItem)] }

    private init(_ share: NetworkShare?) {
        original = share
        localEdited = share != nil
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.title = share.map { L("Edit “%@”", $0.name) } ?? L("Add Network Location")
        super.init(window: panel)
        panel.delegate = self
        build(in: panel)
        fill(with: share)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Layout

    private func build(in panel: NSPanel) {
        kindPopup.addItems(withTitles: NetworkShare.Kind.allCases.map(\.rawValue))
        kindPopup.target = self
        kindPopup.action = #selector(kindChanged(_:))
        for field in [nameField, hostField, portField, userField, remoteField, localField, groupField, keyField] {
            field.delegate = self
            field.lineBreakMode = .byTruncatingMiddle
            field.cell?.usesSingleLineMode = true
        }
        groupField.placeholderString = L("Optional. Locations in a group connect together.")
        keyField.placeholderString = L("Optional. Uses your usual SSH keys and agent.")
        portField.widthAnchor.constraint(equalToConstant: 70).isActive = true

        let server = NSStackView(views: [hostField, UI.label(L("Port:"), color: .secondaryLabelColor), portField])
        server.spacing = 8
        chooseButtons = [button(L("Choose…"), #selector(chooseFolder(_:))), button(L("Choose…"), #selector(chooseKey(_:)))]
        let local = NSStackView(views: [localField, chooseButtons[0]])
        local.spacing = 8
        let key = NSStackView(views: [keyField, chooseButtons[1]])
        key.spacing = 8
        let sshOptions = NSStackView(views: [followBox, fskitBox])
        sshOptions.orientation = .vertical
        sshOptions.alignment = .leading
        sshOptions.spacing = 6

        let rows: [[NSView]] = [
            [caption(L("Name:")), nameField],
            [caption(L("Type:")), kindPopup],
            [caption(L("Server:")), server],
            [caption(L("User:")), userField],
            [caption(L("Path on server:")), remoteField],
            [caption(L("Local folder:")), local],
            [caption(L("Group:")), groupField],
            [NSGridCell.emptyContentView, readOnlyBox],
            [caption(L("SSH key:")), key],
            [NSGridCell.emptyContentView, sshOptions],
        ]
        userRow = 3
        keyRow = 8
        sshOptionsRow = 9
        grid = NSGridView(views: rows)
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false

        for label in [note, errorLabel] {
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 0
            label.preferredMaxLayoutWidth = 480
        }
        let cancel = NSButton(title: L("Cancel"), target: self, action: #selector(cancel(_:)))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: L("Save"), target: self, action: #selector(save(_:)))
        save.keyEquivalent = "\r"
        let buttons = NSStackView()
        buttons.setViews([cancel, save], in: .trailing)
        buttons.spacing = 10

        let column = NSStackView(views: [grid, note, errorLabel, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 12
        column.setCustomSpacing(18, after: errorLabel)
        column.translatesAutoresizingMaskIntoConstraints = false
        guard let content = panel.contentView else { return }
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            nameField.widthAnchor.constraint(equalToConstant: 340),
            buttons.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    private func caption(_ text: String) -> NSTextField { UI.label(text, color: .secondaryLabelColor) }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    private func fill(with share: NetworkShare?) {
        let share = share ?? NetworkShare(name: "", kind: .smb, host: "", remotePath: "/", localPath: "~/Volumes/")
        nameField.stringValue = share.name
        kindPopup.selectItem(at: NetworkShare.Kind.allCases.firstIndex(of: share.kind) ?? 0)
        hostField.stringValue = share.host
        portField.stringValue = share.port.map(String.init) ?? ""
        userField.stringValue = share.user ?? ""
        remoteField.stringValue = original == nil ? "" : share.remotePath
        localField.stringValue = original == nil ? "" : share.localPath
        groupField.stringValue = share.group ?? ""
        keyField.stringValue = share.sshKey ?? ""
        readOnlyBox.state = share.readOnly ? .on : .off
        followBox.state = share.followSymlinks ? .on : .off
        fskitBox.state = share.usesFSKit ? .on : .off
        if original == nil { localField.placeholderString = NetworkShare.defaultLocalPath(for: L("Name")) }
        if let original, NetworkLocations.shared.states()[original.id]?.isConnected == true
            || NetworkLocations.shared.busy[original.id] != nil {
            for control in [kindPopup, hostField, portField, userField, remoteField, localField, keyField,
                            readOnlyBox, followBox, fskitBox] + chooseButtons as [NSControl] { control.isEnabled = false }
            lockedNote = L("Disconnect this location to change its connection settings.")
        }
        kindChanged(nil)
    }

    private var lockedNote: String?

    // MARK: Fields

    @objc private func kindChanged(_ sender: Any?) {
        let kind = kind
        grid.row(at: userRow).isHidden = kind == .nfs
        grid.row(at: keyRow).isHidden = kind != .sshfs
        grid.row(at: sshOptionsRow).isHidden = kind != .sshfs
        switch kind {
        case .smb:
            portField.placeholderString = "445"
            userField.placeholderString = L("Optional. Type guest for guest access.")
            remoteField.placeholderString = L("/Share name")
        case .nfs:
            portField.placeholderString = "2049"
            remoteField.placeholderString = L("/path/exported/by/the/server")
        case .sshfs:
            portField.placeholderString = "22"
            userField.placeholderString = L("Optional. Uses your SSH settings.")
            remoteField.placeholderString = L("/path/on/the/server")
        }
        var notes = [lockedNote].compactMap { $0 }
        if kind == .sshfs && !SSHFSCommand.candidates.contains(where: FileManager.default.isExecutableFile(atPath:)) {
            notes.append(NetworkMountFailure.sshfsMissing.message)
        }
        if kind == .nfs {
            notes.append(L("Explorer connects without admin rights, so the server must accept connections from normal ports (the insecure export option on Linux)."))
        }
        note.stringValue = notes.joined(separator: "\n")
        note.isHidden = notes.isEmpty
        errorLabel.isHidden = errorLabel.stringValue.isEmpty
        fitWindow()
    }

    /// Shrinks or grows the window to its rows, keeping its top edge in place.
    private func fitWindow() {
        guard let window, let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = NSSize(width: content.frame.width, height: content.fittingSize.height)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        if field === localField { localEdited = !localField.stringValue.isEmpty }
        if field === nameField, !localEdited {
            let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
            localField.placeholderString = NetworkShare.defaultLocalPath(for: name.isEmpty ? L("Name") : name)
        }
    }

    @objc private func chooseFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = L("Choose")
        panel.message = L("Choose an empty folder for this location.")
        guard let window else { return }
        panel.directoryURL = currentShare().mountPointURL.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.localField.stringValue = Self.tilde(url.path)
            self.localEdited = true
        }
    }

    @objc private func chooseKey(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh", isDirectory: true)
        panel.prompt = L("Choose")
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.keyField.stringValue = Self.tilde(url.path)
        }
    }

    /// Paths in the home folder are saved as "~/...", so they keep working if the home folder moves.
    private static func tilde(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    // MARK: Saving

    private func text(_ field: NSTextField) -> String? {
        let value = field.stringValue.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }

    /// The location as the fields describe it now.
    private func currentShare() -> NetworkShare {
        let name = text(nameField) ?? ""
        let kind = kind
        let port: Int? = text(portField).map { Int($0) ?? -1 }
        return NetworkShare(
            id: original?.id ?? UUID(), name: name, kind: kind, host: text(hostField) ?? "", port: port,
            user: kind == .nfs ? nil : text(userField), remotePath: text(remoteField) ?? "",
            localPath: text(localField) ?? NetworkShare.defaultLocalPath(for: name), group: text(groupField),
            readOnly: readOnlyBox.state == .on, sshKey: kind == .sshfs ? text(keyField) : nil,
            followSymlinks: kind == .sshfs && followBox.state == .on, usesFSKit: kind == .sshfs && fskitBox.state == .on)
    }

    @objc private func save(_ sender: Any?) {
        let share = currentShare()
        let locations = NetworkLocations.shared
        var list = locations.shares
        if let index = list.firstIndex(where: { $0.id == share.id }) { list[index] = share } else { list.append(share) }
        if let (_, issue) = NetworkShare.validate(list) {
            errorLabel.stringValue = issue.message
            errorLabel.isHidden = false
            fitWindow()
            return
        }
        do {
            try locations.save(list)
        } catch {
            NetworkLocationCommands.shared.showSaveError(error)
            return
        }
        window?.performClose(sender)
    }

    @objc private func cancel(_ sender: Any?) {
        window?.performClose(sender)
    }

    func windowWillClose(_ notification: Notification) {
        Self.open.removeAll { $0 === self }
    }
}
