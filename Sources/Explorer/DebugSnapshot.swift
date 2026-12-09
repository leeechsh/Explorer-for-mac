import AppKit

#if DEBUG

/// Snapshots for checking the UI. Only in debug builds, and only runs when EXPLORER_SNAPSHOT_DIR is set.
/// Shows set scenes (details, icons, This Mac, empty folder) in the first window in light and dark in turn, captures one with overflowing tabs,
/// saves the window contents to PNG with NSView.cacheDisplay, then quits. Screen Recording permission is not needed.
@MainActor
enum DebugSnapshot {
    static var isRequested: Bool { ProcessInfo.processInfo.environment["EXPLORER_SNAPSHOT_DIR"] != nil }

    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["EXPLORER_SNAPSHOT_DIR"] else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        let demo = ProcessInfo.processInfo.environment["EXPLORER_DEMO"] != nil
        let network = ProcessInfo.processInfo.environment["EXPLORER_NETWORK_DEMO"]
        Task { @MainActor in
            if let network { await runNetwork(into: folder, connecting: network) }
            else if demo { await runDemo(into: folder) } else { await run(into: folder) }
            NSApp.terminate(nil)
        }
    }

    /// Demo scenes for introductions. Saves numbered PNGs with the scene description after the file name.
    /// Give EXPLORER_DEMO=1 together with EXPLORER_SNAPSHOT_DIR. The start folder must contain subfolders and files.
    private static func runDemo(into folder: URL) async {
        await pause(1.2)
        guard let window = NSApp.windows.first(where: { $0.browserTabs != nil }),
              let tabs = window.browserTabs, let browser = tabs.selectedBrowser else { return }
        let start = browser.currentURL
        NSApp.appearance = NSAppearance(named: .aqua)
        var step = 0
        func shot(_ name: String) {
            step += 1
            capture(window, folder.appendingPathComponent(String(format: "%02d-%@.png", step, name)))
        }
        // Match names without extensions so it still works if the sample folder's file types change.
        func select(_ names: [String]) {
            let stems = Set(names.map { ($0 as NSString).deletingPathExtension })
            let indexes = IndexSet(browser.fileList.items.enumerated()
                .filter { stems.contains(($0.element.name as NSString).deletingPathExtension) }.map(\.offset))
            browser.fileList.select(indexes: indexes)
        }

        browser.setViewMode(.details)
        select(["Client Work"])
        await pause()
        shot("folders-first")

        browser.openSelection(nil)
        await pause()
        select([])
        shot("enter-opens")

        browser.goBack(nil)
        await pause()
        select(["Roadmap 2027.md"])
        await pause(0.4)
        browser.renameSelection(nil)
        await pause()
        shot("f2-renames")
        browser.fileList.cancelRename()
        await pause(0.4)

        select(["Invoice 2.pdf", "Invoice 9.pdf", "Invoice 10.pdf"])
        browser.cut(nil)
        await pause()
        shot("cut-paste")

        browser.addressBar.beginEditing(text: "~/Documents/Projects/Client Work")
        await pause()
        shot("type-a-path")
        browser.navigate(to: start)
        await pause(0.4)

        browser.navigate(to: Location.thisMac)
        await pause()
        shot("this-mac")

        AppDelegate.shared.openTab(in: window, at: start)
        await pause()
        NSApp.appearance = NSAppearance(named: .darkAqua)
        tabs.selectedBrowser?.setViewMode(.largeIcons)
        await pause()
        shot("tabs-dark")
    }

    /// Network location scenes: This Mac, the editor for each kind, a locked editor, and connecting then disconnecting
    /// the saved location named `connecting` (EXPLORER_NETWORK_DEMO). Card menus are written to menus.txt.
    private static func runNetwork(into folder: URL, connecting name: String) async {
        await pause(1.2)
        guard let window = NSApp.windows.first(where: { $0.browserTabs != nil }),
              let browser = window.browserTabs?.selectedBrowser else { return }
        NSApp.appearance = NSAppearance(named: .aqua)
        var step = 0
        func shot(_ scene: String, _ target: NSWindow? = nil) {
            step += 1
            capture(target ?? window, folder.appendingPathComponent(String(format: "%02d-%@.png", step, scene)))
        }
        func views<T: NSView>(_ type: T.Type, in root: NSView) -> [T] {
            root.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + views(type, in: $0) }
        }
        func card(_ title: String) -> CardView? {
            views(CardView.self, in: browser.thisMacView).first { $0.menu != nil && ($0.accessibilityLabel() ?? "").hasPrefix(title + ",") }
        }
        func editor() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.windowController is NetworkLocationEditor } }
        func wait(_ seconds: Double, until done: () -> Bool) async {
            for _ in 0..<Int(seconds * 4) where !done() { await pause(0.25) }
        }
        let locations = NetworkLocations.shared

        browser.navigate(to: Location.thisMac)
        await pause()
        shot("this-mac")
        let menus = views(CardView.self, in: browser.thisMacView).compactMap { card -> String? in
            guard let menu = card.menu else { return nil }
            let items = menu.items.map { $0.isSeparatorItem ? "---" : "\($0.title)\($0.isEnabled ? "" : " (disabled)")" }
            return (card.accessibilityLabel() ?? "") + "\n  " + items.joined(separator: "\n  ")
        }
        try? menus.joined(separator: "\n").write(to: folder.appendingPathComponent("menus.txt"), atomically: true, encoding: .utf8)

        NetworkLocationEditor.show(editing: nil)
        await pause()
        if let panel = editor(), let popup = views(NSPopUpButton.self, in: panel.contentView!).first {
            for (index, kind) in ["smb", "nfs", "sshfs"].enumerated() {
                popup.selectItem(at: index)
                _ = popup.target?.perform(popup.action, with: popup)
                await pause(0.4)
                shot("editor-new-\(kind)", panel)
            }
            views(NSButton.self, in: panel.contentView!).first { $0.title == L("Save") }?.performClick(nil)
            await pause(0.4)
            shot("editor-invalid", panel)
            panel.close()
        }
        if let connected = locations.shares.first(where: { locations.states()[$0.id]?.isConnected == true }) {
            NetworkLocationEditor.show(editing: connected)
            await pause()
            if let panel = editor() { shot("editor-locked", panel); panel.close() }
        }

        guard let share = locations.shares.first(where: { $0.name == name }) else { return }
        card(name)?.accessibilityPerformPress()
        await pause(0.3)
        shot("connecting")
        await wait(30) { Location.same(browser.currentURL, share.mountPointURL) }
        await pause()
        shot("opened-after-connect")
        browser.navigate(to: Location.thisMac)
        await pause()
        shot("this-mac-connected")
        if let item = card(name)?.menu?.items.first(where: { $0.title == L("Disconnect") }), let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
        }
        await wait(30) { locations.busy.isEmpty && locations.states()[share.id] == .disconnected }
        await pause()
        shot("this-mac-disconnected")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await pause()
        shot("this-mac-dark")
    }

    private static func pause(_ seconds: Double = 0.8) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func run(into folder: URL) async {
        await pause(1.2)
        guard let window = NSApp.windows.first(where: { $0.browserTabs != nil }),
              let tabs = window.browserTabs, let first = tabs.selectedBrowser else { return }
        let start = first.currentURL
        let folders = first.fileList.items.filter(\.isNavigable).map(\.url)
        let fm = FileManager.default
        let emptyFolder = folders.first { ((try? fm.contentsOfDirectory(atPath: $0.path)) ?? ["x"]).isEmpty }
        // Open a second tab, then come back to the first. The tab strip shows two tabs.
        AppDelegate.shared.openTab(in: window, at: folders.first ?? start)
        await pause()
        tabs.select(0)
        await pause()
        if first.fileList.items.count > 1 { first.fileList.select(indexes: [1]) }

        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            first.setViewMode(.details)
            first.navigate(to: start)
            await pause()
            if first.fileList.items.count > 1 { first.fileList.select(indexes: [1]) }
            await pause(0.4)
            capture(window, folder.appendingPathComponent("\(name)-list.png"))

            first.setViewMode(.largeIcons)
            await pause()
            capture(window, folder.appendingPathComponent("\(name)-icons.png"))
            first.setViewMode(.details)

            first.navigate(to: Location.thisMac)
            await pause()
            capture(window, folder.appendingPathComponent("\(name)-thismac.png"))

            if let emptyFolder {
                first.navigate(to: emptyFolder)
                await pause()
                capture(window, folder.appendingPathComponent("\(name)-empty.png"))
            }
        }

        // Left and right arrows when tabs overflow.
        NSApp.appearance = NSAppearance(named: .aqua)
        for _ in 0..<14 { AppDelegate.shared.openTab(in: window, at: start) }
        await pause()
        capture(window, folder.appendingPathComponent("light-tabs-overflow.png"))
    }

    private static func capture(_ window: NSWindow, _ url: URL) {
        // Capture the theme frame so the title bar's traffic lights are included.
        guard let root = window.contentView?.superview ?? window.contentView,
              let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: rep)
        // Capturing the theme frame leaves out NSTableView rows and headers. Capture the visible table, header and notice separately and overlay them in place.
        if let list = window.activeBrowser?.fileList, !list.tableView.isHiddenOrHasHiddenAncestor,
           let clip = list.tableView.enclosingScrollView?.contentView, let context = NSGraphicsContext(bitmapImageRep: rep) {
            var parts: [(NSView, NSRect, NSView)] = [(list.tableView, clip.documentVisibleRect, clip)]
            if let header = list.tableView.headerView, let headerClip = header.superview {
                parts.append((header, header.visibleRect, headerClip))
            }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            for (view, source, frameView) in parts {
                guard let part = view.bitmapImageRepForCachingDisplay(in: source) else { continue }
                view.cacheDisplay(in: source, to: part)
                let target = root.convert(frameView.frame, from: frameView.superview)
                let rect = root.isFlipped
                    ? NSRect(x: target.minX, y: root.bounds.height - target.maxY, width: target.width, height: target.height)
                    : target
                part.draw(in: rect)
            }
            // Redraw only the notice text, without its background.
            let label = list.messageLabel
            if !label.isHidden {
                let target = root.convert(label.frame, from: label.superview)
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    label.attributedStringValue.draw(in: NSRect(x: target.minX, y: target.minY, width: target.width + 4,
                                                                height: target.height))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
