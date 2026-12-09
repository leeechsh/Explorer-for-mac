import AppKit
import ExplorerCore

/// Connects NSPasteboard and FileClipboard (F2, F12).
/// Both copy and cut write file URLs to the pasteboard, so they exchange with Finder.
/// The pasteboard cannot mark a cut, so changeCount decides.
@MainActor
enum ClipboardBridge {
    private static var pasteboard: NSPasteboard { .general }
    private static let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

    static func write(_ urls: [URL], mode: FileClipboard.Mode) {
        guard !urls.isEmpty else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.writeObjects(urls.map { $0 as NSURL })
        let state = AppState.shared
        state.clipboard.set(urls, mode: mode)
        state.clipboardChangeCount = pb.changeCount
        state.post(AppState.clipboardChanged)
    }

    /// URLs and action to paste, and the pasteboard changeCount when read. If another app changed the pasteboard, the cut is dropped and treated as a copy.
    static func readForPaste() -> (urls: [URL], mode: FileClipboard.Mode, changeCount: Int)? {
        let pb = pasteboard
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [URL],
              !urls.isEmpty else { return nil }
        syncWithPasteboard()
        let state = AppState.shared
        if state.clipboard.mode == .cut, pb.changeCount == state.clipboardChangeCount {
            return (urls, .cut, pb.changeCount)
        }
        return (urls, .copy, pb.changeCount)
    }

    static var canPaste: Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: fileOptions)
    }

    /// After pasting a cut, clear the pasteboard like Windows.
    /// If something new was copied during the operation (changeCount differs), leave it.
    static func finishCutPaste(changeCount: Int) {
        guard pasteboard.changeCount == changeCount else { return }
        pasteboard.clearContents()
        clearCutState()
    }

    static func clearCutState() {
        let state = AppState.shared
        guard !state.clipboard.urls.isEmpty else { return }
        state.clipboard.clear()
        state.post(AppState.clipboardChanged)
    }

    /// If another app overwrote the pasteboard, undo the dimming (V8).
    static func syncWithPasteboard() {
        let state = AppState.shared
        if state.clipboard.mode == .cut, pasteboard.changeCount != state.clipboardChangeCount {
            clearCutState()
        }
    }

    /// F12 copy as path. One per line for several items.
    static func copyPaths(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let pb = pasteboard
        pb.clearContents()
        pb.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        clearCutState()
    }
}

/// Decides whether an item shows dimmed like a cut item, based on the pasteboard state.
@MainActor
func itemAlpha(_ item: FileItem) -> CGFloat {
    if AppState.shared.clipboard.isCut(item.url) { return 0.45 }
    return item.isHidden ? 0.6 : 1
}
