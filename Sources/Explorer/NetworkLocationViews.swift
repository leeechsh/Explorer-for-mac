import AppKit
import ExplorerCore

/// Cards, menus and commands for network locations on the This Mac page and in the File menu.
@MainActor
final class NetworkLocationCommands: NSObject, NSMenuItemValidation {
    static let shared = NetworkLocationCommands()

    private var locations: NetworkLocations { .shared }

    // MARK: Cards

    /// A card for each saved location, showing its state from the mount table. `open` shows a connected location's folder.
    func cards(states: [UUID: NetworkShareState], open: @escaping (URL) -> Void) -> [CardView] {
        locations.shares.map { share in
            let state = states[share.id] ?? .disconnected
            let card = CardView(title: share.name, subtitle: subtitle(share, state), icon: icon(connected: state.isConnected),
                                url: share.mountPointURL, volume: nil)
            var tip = "\(share.kind.rawValue)  \(share.kind == .smb ? "//\(share.host)\(share.remotePath)" : share.source)\n\(share.mountPoint)"
            if let error = locations.errors[share.id] { tip += "\n\n" + error }
            card.toolTip = tip
            card.menu = menu(for: share, state: state)
            card.onOpen = { [weak self] _ in self?.open(share, then: open) }
            return card
        }
    }

    private func subtitle(_ share: NetworkShare, _ state: NetworkShareState) -> String {
        if let connecting = locations.busy[share.id] { return connecting ? L("Connecting…") : L("Disconnecting…") }
        switch state {
        case .connected(let readOnly): return readOnly ? L("Connected, read-only") : L("Connected")
        case .occupied: return L("Folder used by another volume")
        case .disconnected: return locations.errors[share.id] == nil ? L("Not connected") : L("Couldn’t connect")
        }
    }

    private func icon(connected: Bool) -> NSImage {
        let image = Theme.symbol("externaldrive.connected.to.line.below", nil, size: 26)
        let color = connected ? Theme.accent : Theme.secondaryText
        return image.withSymbolConfiguration(.init(paletteColors: [color])) ?? image
    }

    /// Opens a connected location; connects one that isn't, then opens it.
    private func open(_ share: NetworkShare, then open: @escaping (URL) -> Void) {
        guard locations.busy[share.id] == nil else { return }
        switch locations.states()[share.id] ?? .disconnected {
        case .connected: open(share.mountPointURL)
        case .occupied: showError(share, locations.errors[share.id] ?? NetworkMountFailure.occupied.message)
        case .disconnected:
            locations.perform([share], connect: true) { [weak self] failures in
                if let error = failures[share.id] { self?.showError(share, error) } else { open(share.mountPointURL) }
            }
        }
    }

    // MARK: Menu

    private func menu(for share: NetworkShare, state: NetworkShareState) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let busy = locations.busy[share.id] != nil
        func add(_ title: String, _ action: Selector, enabled: Bool = true, value: Any = share.id) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.isEnabled = enabled && !busy
            menu.addItem(item)
        }
        if state.isConnected {
            add(L("Disconnect"), #selector(disconnect(_:)))
        } else {
            add(L("Connect"), #selector(connect(_:)), enabled: state == .disconnected)
        }
        if let group = share.group, !group.isEmpty {
            menu.addItem(.separator())
            add(L("Connect Group “%@”", group), #selector(connectGroup(_:)), value: group)
            add(L("Disconnect Group “%@”", group), #selector(disconnectGroup(_:)), value: group)
            add(L("Remove Group “%@”", group), #selector(removeGroup(_:)), value: group)
        }
        menu.addItem(.separator())
        add(L("Edit…"), #selector(edit(_:)))
        if locations.errors[share.id] != nil { add(L("Show Last Error…"), #selector(showLastError(_:))) }
        add(L("Remove…"), #selector(remove(_:)), enabled: !state.isConnected)
        return menu
    }

    private func share(_ sender: Any?) -> NetworkShare? {
        guard let id = (sender as? NSMenuItem)?.representedObject as? UUID else { return nil }
        return locations.shares.first { $0.id == id }
    }

    @objc func connect(_ sender: Any?) {
        guard let share = share(sender) else { return }
        locations.perform([share], connect: true) { [weak self] in self?.report($0) }
    }

    @objc func disconnect(_ sender: Any?) {
        guard let share = share(sender) else { return }
        locations.perform([share], connect: false) { [weak self] in self?.report($0) }
    }

    /// A group connects in saved order and disconnects in reverse, so folders mounted inside others come and go in order.
    @objc func connectGroup(_ sender: Any?) {
        guard let group = (sender as? NSMenuItem)?.representedObject as? String else { return }
        locations.perform(locations.group(group), connect: true) { [weak self] in self?.report($0) }
    }

    @objc func disconnectGroup(_ sender: Any?) {
        guard let group = (sender as? NSMenuItem)?.representedObject as? String else { return }
        locations.perform(locations.group(group).reversed(), connect: false) { [weak self] in self?.report($0) }
    }

    /// Takes the group off every location in it. The locations stay, and connected ones stay connected.
    @objc func removeGroup(_ sender: Any?) {
        guard let group = (sender as? NSMenuItem)?.representedObject as? String else { return }
        let list = locations.shares.map { share -> NetworkShare in
            var share = share
            if share.group == group { share.group = nil }
            return share
        }
        do { try locations.save(list) } catch { showSaveError(error) }
    }

    @objc func edit(_ sender: Any?) {
        guard let share = share(sender) else { return }
        NetworkLocationEditor.show(editing: share)
    }

    @objc func showLastError(_ sender: Any?) {
        guard let share = share(sender), let error = locations.errors[share.id] else { return }
        showError(share, error)
    }

    @objc func remove(_ sender: Any?) {
        guard let share = share(sender) else { return }
        let alert = NSAlert()
        alert.messageText = L("Remove “%@”?", share.name)
        alert.informativeText = L("Only the saved settings are removed. Files on the server and in the local folder aren’t changed.")
        alert.addButton(withTitle: L("Remove"))
        alert.addButton(withTitle: L("Cancel"))
        present(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            do { try self.locations.save(self.locations.shares.filter { $0.id != share.id }) } catch { self.showSaveError(error) }
        }
    }

    // MARK: File menu

    @objc func addLocation(_ sender: Any?) {
        NetworkLocationEditor.show(editing: nil)
    }

    @objc func importFromMountBar(_ sender: Any?) {
        let alert = NSAlert()
        do {
            let added = try locations.add(MountBarImport.shares())
            alert.messageText = added == 0 ? L("No new network locations to import.")
                : L("Imported %d network locations from MountBar.", added)
            alert.informativeText = L("Locations whose local folder is already used were skipped. MountBar’s reserved-port NFS mode isn’t used: the server must accept connections from normal ports.")
        } catch {
            showSaveError(error)
            return
        }
        present(alert)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(importFromMountBar(_:)) {
            return FileManager.default.fileExists(atPath: MountBarImport.defaultURL.path)
        }
        return true
    }

    // MARK: Alerts

    /// Shows failures from an operation the user started. Several are listed together.
    private func report(_ failures: [UUID: String]) {
        guard !failures.isEmpty else { return }
        let names = locations.shares.filter { failures[$0.id] != nil }
        if names.count == 1, let share = names.first { showError(share, failures[share.id]!); return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("%d network locations couldn’t be changed.", failures.count)
        alert.informativeText = names.map { "\($0.name): \(failures[$0.id]!)" }.joined(separator: "\n\n")
        present(alert)
    }

    private func showError(_ share: NetworkShare, _ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = share.name
        alert.informativeText = message
        present(alert)
    }

    func showSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("The network locations couldn’t be saved.")
        switch error as? NetworkShareStore.StoreError {
        case .unreadable:
            alert.informativeText = L("The saved file can’t be read, so it wasn’t replaced: %@", NetworkShareStore.defaultFileURL.path)
        case .invalid(_, let issue): alert.informativeText = issue.message
        case nil: alert.informativeText = error.localizedDescription
        }
        present(alert)
    }

    /// As a sheet on the key window, or on a browser window while Explorer is in the background, when there is one.
    func present(_ alert: NSAlert, then handler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        let window = NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible && $0.browserTabs != nil }
        if let window, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { handler?($0) }
        } else {
            handler?(alert.runModal())
        }
    }
}

extension NetworkShareState {
    var isConnected: Bool { if case .connected = self { return true } else { return false } }
}
