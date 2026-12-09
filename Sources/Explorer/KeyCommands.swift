import AppKit

/// App-wide key handling (§4).
/// - Turns Ctrl combinations into Cmd combinations so menu shortcuts receive them as is.
/// - Handles keys that are hard to express as menus: Ctrl+Tab tab switching, Ctrl+D, E, Y, F3, F4, F5 and ⌥D.
/// - While typing (address bar, rename, input method composition), file shortcuts are not intercepted.
@MainActor
enum GlobalKeyHandler {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
        }
    }

    private enum Key {
        static let tab: UInt16 = 48, space: UInt16 = 49, returnKey: UInt16 = 36, escape: UInt16 = 53
        static let backspace: UInt16 = 51, forwardDelete: UInt16 = 117, enter: UInt16 = 76
        static let f2: UInt16 = 120, f3: UInt16 = 99, f4: UInt16 = 118, f5: UInt16 = 96
        static let d: UInt16 = 2, e: UInt16 = 14, y: UInt16 = 16
        static let home: UInt16 = 115, end: UInt16 = 119, pageUp: UInt16 = 116, pageDown: UInt16 = 121
        static let arrows: Set<UInt16> = [123, 124, 125, 126]
        /// Keys the text field must get before menu shortcuts while typing (Cmd+↑, Cmd+⌫ and so on).
        static let textEditing: Set<UInt16> = arrows.union([backspace, forwardDelete, home, end, pageUp, pageDown, f2])
    }

    /// Finds the ASCII character from the key code (US layout) so Ctrl+C becomes Cmd+C even with a Korean or other non-Latin input source.
    private static let asciiForKeyCode: [UInt16: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b",
        12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4",
        22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "o",
        32: "u", 33: "[", 34: "i", 35: "p", 37: "l", 38: "j", 39: "'", 40: "k", 41: ";", 42: "\\",
        43: ",", 44: "/", 45: "n", 46: "m", 47: ".", 50: "`",
    ]

    /// Keys turned from Ctrl to Cmd while typing. Other Ctrl keys (Ctrl+A, E, K and so on) stay macOS editing keys.
    private static let textRemapKeys: Set<String> = ["c", "v", "x", "z", "y"]

    private static func handle(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let window = event.window ?? NSApp.keyWindow

        // Leave every key alone during input method composition.
        if hasMarkedText(in: window) { return event }

        // Ctrl+Tab / Ctrl+Shift+Tab: switch tabs
        if event.keyCode == Key.tab, flags.contains(.control), !flags.contains(.command) {
            if let tabs = window?.browserTabs {
                if flags.contains(.shift) { tabs.selectPreviousTab(nil) } else { tabs.selectNextTab(nil) }
            }
            return nil
        }

        let editing = isEditingText(in: window)
        let browser = window?.activeBrowser

        // Send cursor and delete keys straight to the text field while typing, so they don't leak to menu shortcuts
        // (Cmd+↑ enclosing folder, Cmd+⌫ Trash, F2 rename).
        if editing, Key.textEditing.contains(event.keyCode), !flags.contains(.control),
           let responder = window?.firstResponder {
            responder.keyDown(with: event)
            return nil
        }

        // Function keys only without modifiers and only when not typing, so F5 during rename does not drop the input.
        if flags.isEmpty, let browser, !editing {
            switch event.keyCode {
            case Key.f3: browser.focusSearch(nil); return nil
            case Key.f4: browser.focusAddressBar(nil); return nil
            case Key.f5: browser.refresh(nil); return nil
            default: break
            }
        }

        // ⌥D: address bar. Left alone while typing.
        if flags == .option, event.keyCode == Key.d, let browser, !editing {
            browser.focusAddressBar(nil)
            return nil
        }

        // Ctrl-only keys: Ctrl+D Trash (unlike Cmd+D), Ctrl+E search, Ctrl+Y redo.
        if flags == .control, let browser, !editing {
            switch event.keyCode {
            case Key.d: browser.moveToTrash(nil); return nil
            case Key.e: browser.focusSearch(nil); return nil
            case Key.y: browser.redo(nil); return nil
            default: break
            }
        }

        // Ctrl → Cmd
        if flags.contains(.control), !flags.contains(.command),
           let remapped = remapControl(event, flags: flags, editing: editing) {
            return remapped
        }
        return event
    }

    private static func remapControl(_ event: NSEvent, flags: NSEvent.ModifierFlags, editing: Bool) -> NSEvent? {
        let excluded: Set<UInt16> = [Key.tab, Key.space, Key.returnKey, Key.escape, Key.backspace,
                                     Key.forwardDelete, Key.enter]
        if excluded.contains(event.keyCode) || Key.arrows.contains(event.keyCode) { return nil }
        guard let base = asciiForKeyCode[event.keyCode] else { return nil }
        if editing, !textRemapKeys.contains(base) { return nil }
        // In a text field, Ctrl+Y is Cmd+Shift+Z (redo).
        var newFlags = event.modifierFlags
        var key = base
        if base == "y" {
            key = "z"
            newFlags.insert(.shift)
        }
        newFlags.remove(.control)
        newFlags.insert(.command)
        var chars = event.charactersIgnoringModifiers ?? key
        if base == "y" || chars.isEmpty || !chars.allSatisfy(\.isASCII) {
            chars = newFlags.contains(.shift) ? key.uppercased() : key
        }
        return NSEvent.keyEvent(with: .keyDown, location: event.locationInWindow, modifierFlags: newFlags,
                                timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
                                characters: chars.lowercased(), charactersIgnoringModifiers: chars,
                                isARepeat: event.isARepeat, keyCode: base == "y" ? 6 : event.keyCode)
    }

    /// Whether text is being typed, as in the address bar, search field or rename.
    static func isEditingText(in window: NSWindow?) -> Bool {
        window?.firstResponder is NSText
    }

    private static func hasMarkedText(in window: NSWindow?) -> Bool {
        (window?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }
}

extension BrowserViewController {
    /// Keys while the file list has focus (F1, F3, F4, N1, N2, F13).
    func handleListKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 36, 76: // Return, Enter
            if flags.isEmpty { openSelection(nil); return true }
            if flags == .option { showProperties(nil); return true }
        case 125: // ↓
            if flags == .command { openSelection(nil); return true }
        case 126: // ↑
            if flags == .command || flags == .option { goUp(nil); return true }
        case 123: // ←
            if flags == .option { goBack(nil); return true }
        case 124: // →
            if flags == .option { goForward(nil); return true }
        case 51: // Backspace: back, like Windows
            if flags.isEmpty { goBack(nil); return true }
            if flags == .command { moveToTrash(nil); return true }
            if flags == [.command, .option] { deletePermanently(nil); return true }
        case 117: // Delete(⌦ = Fn+⌫)
            if flags.isEmpty { moveToTrash(nil); return true }
            if flags == .shift { deletePermanently(nil); return true }
        case 120: // F2
            if flags.isEmpty { renameSelection(nil); return true }
        case 49: // Space: Quick Look
            if flags.isEmpty { quickLook(nil); return true }
        default:
            break
        }
        return false
    }
}
