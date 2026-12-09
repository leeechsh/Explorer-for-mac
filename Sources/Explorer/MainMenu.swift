import AppKit
import ExplorerCore

/// Main menu. Most items leave target empty so the responder chain sends them to the key window's BrowserViewController.
@MainActor
enum MainMenu {
    typealias B = BrowserViewController

    static func build() -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu()))
        main.addItem(submenu(fileMenu()))
        main.addItem(submenu(editMenu()))
        main.addItem(submenu(viewMenu()))
        main.addItem(submenu(goMenu()))
        let window = windowMenu()
        main.addItem(submenu(window))
        NSApp.windowsMenu = window
        let help = helpMenu()
        main.addItem(submenu(help))
        NSApp.helpMenu = help
        return main
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @discardableResult
    private static func add(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                            _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0, rep: Any? = nil,
                            target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : mods
        item.tag = tag
        item.representedObject = rep
        item.target = target
        menu.addItem(item)
        return item
    }

    private static func key(_ functionKey: Int) -> String {
        String(Character(UnicodeScalar(functionKey)!))
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: L("Explorer"))
        add(menu, L("About Explorer"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        add(menu, L("Check for Updates…"), #selector(UpdateController.checkForUpdates(_:)), target: UpdateController.shared)
        add(menu, L("Check for Updates Automatically"), #selector(UpdateController.toggleAutomaticChecks(_:)), target: UpdateController.shared)
        menu.addItem(.separator())
        let services = NSMenu(title: L("Services"))
        add(menu, L("Services"), nil).submenu = services
        NSApp.servicesMenu = services
        menu.addItem(.separator())
        add(menu, L("Hide Explorer"), #selector(NSApplication.hide(_:)), "h")
        add(menu, L("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        add(menu, L("Show All"), #selector(NSApplication.unhideAllApplications(_:)))
        menu.addItem(.separator())
        add(menu, L("Quit Explorer"), #selector(NSApplication.terminate(_:)), "q")
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: L("File"))
        add(menu, L("New Window"), #selector(AppDelegate.newWindow(_:)), "n")
        add(menu, L("New Tab"), #selector(AppDelegate.newTab(_:)), "t")
        add(menu, L("New Folder"), #selector(B.newFolder(_:)), "n", [.command, .shift])
        add(menu, L("New Text Document"), #selector(B.newTextFile(_:)))
        add(menu, L("Duplicate"), #selector(B.duplicateSelection(_:)), "d")
        menu.addItem(.separator())
        add(menu, L("Open"), #selector(B.openSelection(_:)), key(NSDownArrowFunctionKey))
        add(menu, L("Open in new tab"), #selector(B.openInNewTab(_:)))
        add(menu, L("Quick Look"), #selector(B.quickLook(_:)), "y")
        menu.addItem(.separator())
        add(menu, L("Close Tab"), #selector(NSWindow.performClose(_:)), "w")
        menu.addItem(.separator())
        add(menu, L("Rename"), #selector(B.renameSelection(_:)), key(NSF2FunctionKey), [])
        add(menu, L("Move to Trash"), #selector(B.moveToTrash(_:)), "\u{8}")
        add(menu, L("Delete Permanently…"), #selector(B.deletePermanently(_:)), "\u{8}", [.command, .option])
        menu.addItem(.separator())
        add(menu, L("Compress to ZIP file"), #selector(B.compressSelection(_:)))
        add(menu, L("Extract All"), #selector(B.extractSelection(_:)))
        menu.addItem(.separator())
        add(menu, L("Properties"), #selector(B.showProperties(_:)), "i")
        add(menu, L("Open in Terminal"), #selector(B.openInTerminal(_:)))
        add(menu, L("Show in Finder"), #selector(B.revealInFinder(_:)))
        menu.addItem(.separator())
        let network = NetworkLocationCommands.shared
        add(menu, L("Add Network Location…"), #selector(NetworkLocationCommands.addLocation(_:)), target: network)
        add(menu, L("Import Network Locations from MountBar…"), #selector(NetworkLocationCommands.importFromMountBar(_:)),
            target: network)
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: L("Edit"))
        add(menu, L("Undo"), #selector(B.undo(_:)), "z")
        add(menu, L("Redo"), #selector(B.redo(_:)), "z", [.command, .shift])
        menu.addItem(.separator())
        add(menu, L("Cut"), #selector(B.cut(_:)), "x")
        add(menu, L("Copy"), #selector(B.copy(_:)), "c")
        add(menu, L("Paste"), #selector(B.paste(_:)), "v")
        add(menu, L("Move Here"), #selector(B.pasteMove(_:)), "v", [.command, .option])
        add(menu, L("Copy as path"), #selector(B.copyPath(_:)), "c", [.command, .shift])
        menu.addItem(.separator())
        add(menu, L("Select all"), #selector(NSResponder.selectAll(_:)), "a")
        add(menu, L("Invert selection"), #selector(B.invertSelection(_:)))
        menu.addItem(.separator())
        add(menu, L("Search"), #selector(B.focusSearch(_:)), "f")
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: L("View"))
        for mode in ViewMode.allCases {
            add(menu, mode.title, #selector(B.setViewModeFromMenu(_:)), "\(mode.rawValue)", tag: mode.rawValue)
        }
        menu.addItem(.separator())
        let sort = NSMenu(title: L("Sort by"))
        for (index, key) in SortKey.allCases.enumerated() {
            add(sort, key.title, #selector(B.setSortKeyFromMenu(_:)), tag: index)
        }
        sort.addItem(.separator())
        add(sort, L("Ascending"), #selector(B.setSortDirectionFromMenu(_:)), tag: 1)
        add(sort, L("Descending"), #selector(B.setSortDirectionFromMenu(_:)), tag: 0)
        add(menu, L("Sort by"), nil).submenu = sort
        menu.addItem(.separator())
        add(menu, L("Hidden items"), #selector(B.toggleHiddenFiles(_:)), ".", [.command, .shift])
        add(menu, L("File name extensions"), #selector(B.toggleExtensions(_:)))
        add(menu, L("Preview pane"), #selector(B.togglePreviewPane(_:)), "p", .option)
        menu.addItem(.separator())
        let theme = NSMenu(title: L("Theme"))
        for option in AppState.ThemeMode.allCases {
            add(theme, option.title, #selector(AppDelegate.setTheme(_:)), tag: option.rawValue, target: AppDelegate.shared)
        }
        add(menu, L("Theme"), nil).submenu = theme
        menu.addItem(.separator())
        add(menu, L("Refresh"), #selector(B.refresh(_:)), "r")
        add(menu, L("Go to Address Bar"), #selector(B.focusAddressBar(_:)), "l")
        menu.addItem(.separator())
        add(menu, L("Full Screen"), #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        return menu
    }

    private static func goMenu() -> NSMenu {
        let menu = NSMenu(title: L("Go"))
        add(menu, L("Back"), #selector(B.goBack(_:)), "[")
        add(menu, L("Forward"), #selector(B.goForward(_:)), "]")
        add(menu, L("Enclosing Folder"), #selector(B.goUp(_:)), key(NSUpArrowFunctionKey))
        menu.addItem(.separator())
        add(menu, L("This Mac"), #selector(B.goToFolder(_:)), "c", [.command, .option], rep: Location.thisMac)
        add(menu, L("Home"), #selector(B.goToFolder(_:)), "h", [.command, .shift], rep: Location.home)
        // Same shortcuts as Finder.
        var keys: [String: (String, NSEvent.ModifierFlags)] = [Location.key(Location.applications): ("a", [.command, .shift])]
        for (dir, shortcut) in [(FileManager.SearchPathDirectory.desktopDirectory, ("d", NSEvent.ModifierFlags([.command, .shift]))),
                                (.documentDirectory, ("o", [.command, .shift])), (.downloadsDirectory, ("l", [.command, .option]))] {
            if let url = Location.standard(dir) { keys[Location.key(url)] = shortcut }
        }
        for folder in Location.standardFolders where !Location.same(folder.url, Location.home) {
            let shortcut = keys[Location.key(folder.url)]
            add(menu, folder.title, #selector(B.goToFolder(_:)), shortcut?.0 ?? "", shortcut?.1 ?? [], rep: folder.url)
        }
        if let trash = Location.trash {
            add(menu, L("Trash"), #selector(B.goToFolder(_:)), rep: trash)
        }
        menu.addItem(.separator())
        add(menu, L("Go to Folder…"), #selector(B.focusAddressBar(_:)), "g", [.command, .shift])
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: L("Window"))
        add(menu, L("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m")
        add(menu, L("Zoom"), #selector(NSWindow.performZoom(_:)))
        menu.addItem(.separator())
        add(menu, L("Show Next Tab"), #selector(NSWindow.selectNextTab(_:)), "\t", .control)
        add(menu, L("Show Previous Tab"), #selector(NSWindow.selectPreviousTab(_:)), "\t", [.control, .shift])
        add(menu, L("Move Tab Left"), #selector(BrowserTabsController.moveTabLeft(_:)))
        add(menu, L("Move Tab Right"), #selector(BrowserTabsController.moveTabRight(_:)))
        add(menu, L("Move Tab to New Window"), #selector(NSWindow.moveTabToNewWindow(_:)))
        add(menu, L("Merge All Windows"), #selector(NSWindow.mergeAllWindows(_:)))
        menu.addItem(.separator())
        add(menu, L("Show File Operation Progress"), #selector(AppDelegate.showFileProgress(_:)), target: AppDelegate.shared)
        menu.addItem(.separator())
        add(menu, L("Bring All to Front"), #selector(NSApplication.arrangeInFront(_:)))
        return menu
    }

    private static func helpMenu() -> NSMenu {
        let menu = NSMenu(title: L("Help"))
        let links = ProjectLinks.shared
        add(menu, L("Explorer Help"), #selector(ProjectLinks.openHelp(_:)), target: links)
        add(menu, L("Report an Issue…"), #selector(ProjectLinks.reportIssue(_:)), target: links)
        menu.addItem(.separator())
        add(menu, L("Star on GitHub"), #selector(ProjectLinks.openRepository(_:)), target: links)
        return menu
    }
}

/// GitHub pages opened from the Help menu. Help opens the README for the app language. READMEs exist only in English and Simplified Chinese.
@MainActor
final class ProjectLinks: NSObject {
    static let shared = ProjectLinks()
    private static let repository = "https://github.com/leeechsh/Explorer-for-mac"

    private static var readme: String {
        AppLanguage.code == "zh-Hans" ? "README.zh-CN.md" : "README.md"
    }

    @objc func openHelp(_ sender: Any?) { open("\(Self.repository)/blob/main/\(Self.readme)") }
    @objc func reportIssue(_ sender: Any?) { open("\(Self.repository)/issues/new/choose") }
    @objc func openRepository(_ sender: Any?) { open(Self.repository) }

    private func open(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}

extension SortKey {
    var title: String {
        switch self {
        case .name: return L("Name")
        case .dateModified: return L("Date modified")
        case .type: return L("Type")
        case .size: return L("Size")
        case .dateCreated: return L("Date created")
        }
    }
}
