import AppKit
import ExplorerCore

/// Context menus (§3.5) and command bar drop-down menus.
extension BrowserViewController {
    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, symbol: String? = nil,
                     rep: Any? = nil, key: String = "", mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        item.target = action == nil ? nil : self
        item.representedObject = rep
        if let symbol { item.image = UI.symbol(symbol) }
        menu.addItem(item)
        return item
    }

    /// Right-click on an item.
    func itemMenu(for items: [FileItem]) -> NSMenu {
        let menu = NSMenu()
        let single = items.count == 1 ? items[0] : nil
        let files = items.filter { !$0.isNavigable }

        add(menu, L("Open"), #selector(openSelection(_:)))
        if let file = files.first, files.count == items.count {
            add(menu, L("Open with"), nil).submenu = openWithMenu(for: file.url)
        }
        if items.contains(where: \.isNavigable) {
            add(menu, L("Open in new tab"), #selector(openInNewTab(_:)), symbol: "plus.square.on.square")
        }
        add(menu, L("Quick Look"), #selector(quickLook(_:)), symbol: "eye")
        menu.addItem(.separator())
        add(menu, L("Cut"), #selector(cut(_:)), symbol: "scissors", key: "x")
        add(menu, L("Copy"), #selector(copy(_:)), symbol: "doc.on.doc", key: "c")
        if let single, single.isNavigable, ClipboardBridge.canPaste {
            add(menu, L("Paste"), #selector(paste(_:)), symbol: "doc.on.clipboard", rep: "item")
        }
        add(menu, L("Copy as path"), #selector(copyPath(_:)), symbol: "link", key: "c", mods: [.command, .shift])
        menu.addItem(.separator())
        if single != nil {
            add(menu, L("Rename"), #selector(renameSelection(_:)), symbol: "pencil")
        }
        add(menu, L("Delete"), #selector(moveToTrash(_:)), symbol: "trash")
        menu.addItem(.separator())
        if showsCloudActions {
            add(menu, L("Download Now"), #selector(downloadCloudItems(_:)), symbol: "icloud.and.arrow.down")
            add(menu, L("Free Up Space"), #selector(freeUpCloudSpace(_:)), symbol: "icloud.slash")
            menu.addItem(.separator())
        }
        add(menu, L("Compress to ZIP file"), #selector(compressSelection(_:)), symbol: "doc.zipper")
        if let single, single.fileExtension == "zip" {
            add(menu, L("Extract All"), #selector(extractSelection(_:)), symbol: "arrow.up.bin")
        }
        if let single, single.isNavigable {
            let pinned = state.pins.isPinned(single.url)
            add(menu, pinned ? L("Unpin from Quick access") : L("Pin to Quick access"), #selector(togglePin(_:)),
                symbol: pinned ? "pin.slash" : "pin", rep: single.url)
        }
        menu.addItem(.separator())
        add(menu, L("Open in Terminal"), #selector(openInTerminal(_:)), symbol: "terminal")
        add(menu, L("Show in Finder"), #selector(revealInFinder(_:)), symbol: "folder")
        menu.addItem(.separator())
        add(menu, L("Properties"), #selector(showProperties(_:)), symbol: "info.circle")
        return menu
    }

    /// Right-click on empty space.
    func backgroundMenu() -> NSMenu {
        let menu = NSMenu()
        add(menu, L("View"), nil).submenu = viewMenu()
        add(menu, L("Sort by"), nil).submenu = sortMenu()
        add(menu, L("Refresh"), #selector(refresh(_:)), symbol: "arrow.clockwise")
        menu.addItem(.separator())
        add(menu, L("Paste"), #selector(paste(_:)), symbol: "doc.on.clipboard", rep: "background")
        add(menu, L("Undo"), #selector(undo(_:)), symbol: "arrow.uturn.backward")
        menu.addItem(.separator())
        add(menu, L("New"), nil).submenu = newMenu()
        menu.addItem(.separator())
        add(menu, L("Open in Terminal"), #selector(openInTerminal(_:)), symbol: "terminal", rep: "background")
        add(menu, L("Copy as path"), #selector(copyPath(_:)), symbol: "link", rep: "background")
        add(menu, L("Properties"), #selector(showProperties(_:)), symbol: "info.circle", rep: "background")
        return menu
    }

    func newMenu() -> NSMenu {
        let menu = NSMenu()
        // This Mac isn't a folder, so the only thing to add there is a network location.
        if isThisMac {
            add(menu, L("Network Location…"), #selector(NetworkLocationCommands.addLocation(_:)),
                symbol: "externaldrive.badge.plus").target = NetworkLocationCommands.shared
            return menu
        }
        add(menu, L("Folder"), #selector(newFolder(_:)), symbol: "folder.badge.plus", key: "n", mods: [.command, .shift])
        add(menu, L("Text Document"), #selector(newTextFile(_:)), symbol: "doc.text")
        return menu
    }

    func sortMenu() -> NSMenu {
        let menu = NSMenu()
        for (index, key) in SortKey.allCases.enumerated() {
            add(menu, key.title, #selector(setSortKeyFromMenu(_:))).tag = index
        }
        menu.addItem(.separator())
        add(menu, L("Ascending"), #selector(setSortDirectionFromMenu(_:))).tag = 1
        add(menu, L("Descending"), #selector(setSortDirectionFromMenu(_:))).tag = 0
        return menu
    }

    func viewMenu() -> NSMenu {
        let menu = NSMenu()
        let symbols: [ViewMode: String] = [.details: "list.bullet", .list: "list.dash",
                                           .mediumIcons: "square.grid.3x2", .largeIcons: "square.grid.2x2"]
        for mode in ViewMode.allCases {
            add(menu, mode.title, #selector(setViewModeFromMenu(_:)), symbol: symbols[mode],
                key: "\(mode.rawValue)").tag = mode.rawValue
        }
        menu.addItem(.separator())
        add(menu, L("Hidden items"), #selector(toggleHiddenFiles(_:)), key: ".", mods: [.command, .shift])
        add(menu, L("File name extensions"), #selector(toggleExtensions(_:)))
        add(menu, L("Preview pane"), #selector(togglePreviewPane(_:)), key: "p", mods: .option)
        return menu
    }

    /// The command bar's ··· menu.
    func moreMenu() -> NSMenu {
        let menu = NSMenu()
        add(menu, L("Select all"), #selector(NSResponder.selectAll(_:)), symbol: "checkmark.circle", key: "a")
            .target = nil
        add(menu, L("Invert selection"), #selector(invertSelection(_:)))
        menu.addItem(.separator())
        add(menu, L("Copy as path"), #selector(copyPath(_:)), symbol: "link")
        add(menu, L("Compress to ZIP file"), #selector(compressSelection(_:)), symbol: "doc.zipper")
        add(menu, L("Extract All"), #selector(extractSelection(_:)), symbol: "arrow.up.bin")
        menu.addItem(.separator())
        add(menu, L("Pin to or unpin from Quick access"), #selector(togglePin(_:)), symbol: "pin")
        add(menu, L("Open in Terminal"), #selector(openInTerminal(_:)), symbol: "terminal")
        add(menu, L("Show in Finder"), #selector(revealInFinder(_:)), symbol: "folder")
        menu.addItem(.separator())
        add(menu, L("Properties"), #selector(showProperties(_:)), symbol: "info.circle")
        return menu
    }

    /// F16 Open With. The default app goes on top.
    func openWithMenu(for url: URL) -> NSMenu {
        let menu = NSMenu()
        let workspace = NSWorkspace.shared
        let defaultApp = workspace.urlForApplication(toOpen: url)
        var apps = workspace.urlsForApplications(toOpen: url)
        if let defaultApp {
            apps.removeAll { $0 == defaultApp }
            apps.insert(defaultApp, at: 0)
        }
        for (index, app) in apps.prefix(30).enumerated() {
            var title = FileManager.default.displayName(atPath: app.path)
            if title.hasSuffix(".app") { title = String(title.dropLast(4)) }
            if index == 0, defaultApp != nil { title += L(" (default)") }
            let item = add(menu, title, #selector(openWithApplication(_:)), rep: app)
            let icon = workspace.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            if index == 0, defaultApp != nil, apps.count > 1 { menu.addItem(.separator()) }
        }
        if !apps.isEmpty { menu.addItem(.separator()) }
        add(menu, L("Choose another app…"), #selector(chooseApplication(_:)))
        return menu
    }
}
