import AppKit
import ExplorerCore

/// File operations (§3.3). Core does the real work in the background, then the list is reread.
extension BrowserViewController {
    var selectedURLs: [URL] { fileList.selectedURLs }

    /// If the menu item came from the empty-space menu, the current folder is the target.
    private func isBackgroundSender(_ sender: Any?) -> Bool {
        ((sender as? NSMenuItem)?.representedObject as? String) == "background"
    }

    private func targetURLs(_ sender: Any?) -> [URL] {
        if isBackgroundSender(sender) || selectedURLs.isEmpty {
            return isThisMac ? [] : [currentURL]
        }
        return selectedURLs
    }

    // MARK: Open (F1, F16)

    func open(_ items: [FileItem], inNewTab: Bool = false) {
        guard !items.isEmpty else { return }
        let folders = items.filter(\.isNavigable)
        let files = items.filter { !$0.isNavigable }
        if folders.count == 1, files.isEmpty, !inNewTab {
            navigate(to: folders[0].url)
        } else {
            for folder in folders { openTab(at: folder.url) }
        }
        for file in files { NSWorkspace.shared.open(file.url) }
    }

    @objc func openSelection(_ sender: Any?) {
        open(fileList.selectedItems)
    }

    @objc func openInNewTab(_ sender: Any?) {
        if let url = (sender as? NSMenuItem)?.representedObject as? URL {
            openTab(at: url)
        } else {
            open(fileList.selectedItems.filter(\.isNavigable), inNewTab: true)
        }
    }

    @objc func openWithApplication(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? URL else { return }
        let urls = fileList.selectedItems.filter { !$0.isNavigable }.map(\.url)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc func chooseApplication(_ sender: Any?) {
        let urls = fileList.selectedItems.filter { !$0.isNavigable }.map(\.url)
        guard !urls.isEmpty, let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = L("Open")
        panel.message = L("Choose an app to open this file.")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let app = panel.url else { return }
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: Cut / Copy / Paste (F2, F8, F9, F12)

    @objc func cut(_ sender: Any?) {
        ClipboardBridge.write(selectedURLs, mode: .cut)
    }

    @objc func copy(_ sender: Any?) {
        ClipboardBridge.write(selectedURLs, mode: .copy)
    }

    @objc func paste(_ sender: Any?) {
        guard !isThisMac, let content = ClipboardBridge.readForPaste() else { return }
        var destination = currentURL
        // Pasting after right-clicking a single folder pastes into that folder.
        if (sender as? NSMenuItem)?.representedObject as? String == "item",
           let folder = fileList.selectedItems.first, fileList.selectedItems.count == 1, folder.isNavigable {
            destination = folder.url
        }
        let move = content.mode == .cut
        Task {
            if await performTransfer(content.urls, to: destination, move: move), move {
                ClipboardBridge.finishCutPaste(changeCount: content.changeCount)
            }
        }
    }

    /// Cmd+⌥+V: moves the pasteboard items here. Also moves files copied with Cmd+C in Finder.
    @objc func pasteMove(_ sender: Any?) {
        guard !isThisMac, let content = ClipboardBridge.readForPaste() else { return }
        let destination = currentURL
        Task {
            if await performTransfer(content.urls, to: destination, move: true) {
                ClipboardBridge.finishCutPaste(changeCount: content.changeCount)
            }
        }
    }

    @objc func copyPath(_ sender: Any?) {
        ClipboardBridge.copyPaths(targetURLs(sender))
    }

    /// Used by drag and drop (F10) and drops on the navigation pane.
    func transfer(_ urls: [URL], to destination: URL, move: Bool) {
        Task { await performTransfer(urls, to: destination, move: move) }
    }

    /// On conflicts, asks for a policy per source with the dialog (F8), then copies or moves. true on success.
    /// Folders that clash merge, and conflicts inside them are asked one by one. Skipped sources stay out of the operation.
    /// Questions are asked inside the operation queue too, so they see the files as left by the previous operation.
    @discardableResult
    func performTransfer(_ urls: [URL], to destination: URL, move: Bool) async -> Bool {
        guard !urls.isEmpty else { return false }
        let state = self.state
        let window = view.window
        // Register when queuing so it shows in the progress window while waiting too.
        let job = FileProgressCenter.shared.track(move ? .move : .copy, sources: urls, destination: destination)
        let ticket = job.ticket
        let outcome: Result<OperationResult, Error>? = await state.operations.run {
            defer { job.finish() }
            // If canceled while waiting, don't ask about conflicts.
            if job.isCancelled { return .failure(FileOperationError.cancelled) }
            job.prepare()
            let scanned = await Task.detached(priority: .userInitiated) {
                (ConflictDialog.scan(urls, to: destination), ConflictDialog.isCaseSensitive(destination))
            }.value
            // Canceling in the progress window during a question closes it and returns nil.
            guard !job.isCancelled,
                  let plan = await ConflictDialog.plan(scanned.0, destination: destination, move: move,
                                                       caseSensitive: scanned.1, window: window, job: job),
                  !plan.sources.isEmpty else { return nil }
            if job.isCancelled { return .failure(FileOperationError.cancelled) }
            let sources = plan.sources
            let resolver = plan.resolver
            job.itemCount = sources.count
            job.begin()
            let result = await Task.detached(priority: .userInitiated) {
                Result {
                    let progress = ticket.makeProgress()
                    return move
                        ? try FileOperations.move(sources, to: destination, conflict: resolver.policy(for:), progress: progress)
                        : try FileOperations.copy(sources, to: destination, conflict: resolver.policy(for:), progress: progress)
                }
            }.value
            if case .success(let done) = result { state.pushUndo(done.record) }
            return result
        }
        guard let outcome else { return false }
        let folders = [destination] + urls.map { $0.deletingLastPathComponent() }
        return finishOperation(outcome, renameResult: false, folders: folders) != nil
    }

    /// Cmd+D: duplicates the selection in the same folder as "name - Copy". In search results, each item is duplicated in its own folder.
    @objc func duplicateSelection(_ sender: Any?) {
        let urls = selectedURLs
        guard !urls.isEmpty, !isThisMac else { return }
        var groups: [(parent: URL, urls: [URL])] = []
        for url in urls {
            let parent = url.deletingLastPathComponent()
            if let index = groups.firstIndex(where: { Location.same($0.parent, parent) }) {
                groups[index].urls.append(url)
            } else {
                groups.append((parent, [url]))
            }
        }
        let batches = groups
        Task {
            // Register in the same pass so the queue order matches the progress window order.
            let job = FileProgressCenter.shared.track(.duplicate, sources: urls)
            let ticket = job.ticket
            await runOperation(job: job) {
                var records: [FileOperationRecord] = []
                var created: [URL] = []
                do {
                    for batch in batches {
                        let result = try FileOperations.copy(batch.urls, to: batch.parent, conflict: { _ in .keepBoth },
                                                             progress: ticket.makeProgress())
                        if let record = result.record { records.append(record) }
                        created += result.resultURLs
                    }
                } catch {
                    // Revert the copies made in earlier folders.
                    for record in records.reversed() { _ = try? FileOperations.undo(record) }
                    throw error
                }
                let record: FileOperationRecord? = records.count > 1 ? .compound(records: records) : records.first
                return OperationResult(record: record, resultURLs: created, skipped: [])
            }
        }
    }

    // MARK: Delete (F4)

    @objc func moveToTrash(_ sender: Any?) {
        let urls = selectedURLs
        guard !urls.isEmpty, !isThisMac else { return }
        trash(urls)
    }

    /// Sends to the Trash. If it takes long it shows in the progress window; canceling puts items back.
    func trash(_ urls: [URL]) {
        Task {
            // Register in the same pass so the queue order matches the progress window order.
            let job = FileProgressCenter.shared.track(.trash, sources: urls)
            let ticket = job.ticket
            await runOperation(job: job) { try FileOperations.trash(urls, progress: ticket.makeProgress()) }
        }
    }

    @objc func deletePermanently(_ sender: Any?) {
        let urls = selectedURLs
        guard !urls.isEmpty, !isThisMac, let window = view.window else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = urls.count == 1
            ? L("Are you sure you want to permanently delete “%@”?", urls[0].lastPathComponent)
            : L("Are you sure you want to permanently delete these %d items?", urls.count)
        alert.informativeText = L("This action can’t be undone.")
        alert.addButton(withTitle: L("Delete"))
        alert.addButton(withTitle: L("Cancel"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            Task { @MainActor [weak self] in
                await self?.runOperation {
                    try FileOperations.deletePermanently(urls)
                    return OperationResult(record: nil, resultURLs: [], skipped: [])
                }
            }
        }
    }

    // MARK: Rename and create (F3, F5, F6)

    @objc func renameSelection(_ sender: Any?) {
        let items = fileList.selectedItems
        guard items.count == 1, !isThisMac else { return }
        fileList.beginRename(items[0].url)
    }

    func commitRename(_ item: FileItem, to newName: String) {
        guard newName != item.name else { return }
        let url = item.url
        Task { await runOperation { try FileOperations.rename(url, to: newName) } }
    }

    /// While searching, ends the search, creates the item in the current folder and starts editing its name.
    @objc func newFolder(_ sender: Any?) {
        guard !isThisMac else { return }
        if isSearching { endSearch() }
        let directory = currentURL
        Task { await runOperation(renameResult: true) { try FileOperations.createFolder(in: directory) } }
    }

    @objc func newTextFile(_ sender: Any?) {
        guard !isThisMac else { return }
        if isSearching { endSearch() }
        let directory = currentURL
        Task { await runOperation(renameResult: true) { try FileOperations.createFile(in: directory) } }
    }

    // MARK: Undo (F7)

    @objc func undo(_ sender: Any?) {
        // Cmd+Z while editing the address or a name undoes typing.
        if let manager = textUndoManager { manager.undo(); return }
        guard !state.undoStack.isEmpty else { NSSound.beep(); return }
        Task { await runHistory(redo: false) }
    }

    @objc func redo(_ sender: Any?) {
        if let manager = textUndoManager { manager.redo(); return }
        guard !state.redoStack.isEmpty else { NSSound.beep(); return }
        Task { await runHistory(redo: true) }
    }

    /// Undo and redo also run in turn on the operation queue. The record is taken when its turn comes and moves to the opposite stack only on success.
    /// On failure Core reverts its changes, so the record stays and can be retried after the cause is cleared.
    private func runHistory(redo: Bool) async {
        let state = self.state
        let outcome: Result<Void, Error>? = await state.operations.run {
            guard let record = redo ? state.redoStack.last : state.undoStack.last else { return nil }
            let result = await Task.detached(priority: .userInitiated) {
                Result { try FileOperations.undo(record) }
            }.value
            switch result {
            case .success(let inverse):
                if redo { state.completeRedo(undo: inverse) } else { state.completeUndo(redo: inverse) }
                return .success(())
            case .failure(let error):
                return .failure(error)
            }
        }
        guard let outcome else { NSSound.beep(); return }
        if case .failure(let error) = outcome { presentOperationError(error) }
        state.post(AppState.filesChanged)
        reload()
    }

    /// The undo manager of the text field being typed in, if any.
    private var textUndoManager: UndoManager? {
        guard GlobalKeyHandler.isEditingText(in: view.window) else { return nil }
        return view.window?.firstResponder?.undoManager
    }

    // MARK: Compress (F11)

    @objc func compressSelection(_ sender: Any?) {
        let urls = selectedURLs
        guard let first = urls.first else { return }
        let directory = isSearching ? first.deletingLastPathComponent() : currentURL
        Task { await runOperation { try FileOperations.compress(urls, in: directory) } }
    }

    @objc func extractSelection(_ sender: Any?) {
        guard let zip = fileList.selectedItems.first(where: { $0.fileExtension == "zip" })?.url else { return }
        let directory = zip.deletingLastPathComponent()
        Task { await runOperation { try FileOperations.extract(zip, to: directory) } }
    }

    // MARK: Selection (S3)

    @objc func invertSelection(_ sender: Any?) {
        fileList.invertSelection()
    }

    // MARK: Other (N7, F13, F14, F15)

    @objc func togglePin(_ sender: Any?) {
        // With no folder selected, pin the current folder (as in the Windows command bar).
        let url = ((sender as? NSMenuItem)?.representedObject as? URL)
            ?? fileList.selectedItems.first(where: \.isNavigable)?.url
            ?? (isThisMac ? nil : currentURL)
        guard let url else { return }
        state.togglePin(url)
    }

    @objc func openInTerminal(_ sender: Any?) {
        var folder = isThisMac ? Location.home : currentURL
        if !isBackgroundSender(sender), let item = fileList.selectedItems.first {
            folder = item.isNavigable ? item.url : item.url.deletingLastPathComponent()
        }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([folder], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc func revealInFinder(_ sender: Any?) {
        let urls = targetURLs(sender)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc func showProperties(_ sender: Any?) {
        let urls = targetURLs(sender)
        guard !urls.isEmpty else { return }
        PropertiesWindowController.show(for: urls)
    }

    // MARK: View (V3, V4, V5, V7)

    @objc func setViewModeFromMenu(_ sender: NSMenuItem) {
        if let mode = ViewMode(rawValue: sender.tag) { setViewMode(mode) }
    }

    @objc func setSortKeyFromMenu(_ sender: NSMenuItem) {
        guard SortKey.allCases.indices.contains(sender.tag) else { return }
        var order = sortOrder
        order.key = SortKey.allCases[sender.tag]
        setSortOrder(order)
    }

    @objc func setSortDirectionFromMenu(_ sender: NSMenuItem) {
        var order = sortOrder
        order.ascending = sender.tag == 1
        setSortOrder(order)
    }

    @objc func toggleHiddenFiles(_ sender: Any?) {
        state.showHidden.toggle()
    }

    @objc func toggleExtensions(_ sender: Any?) {
        state.showExtensions.toggle()
    }

    @objc func togglePreviewPane(_ sender: Any?) {
        setPreviewVisible(!previewVisible)
    }

    @objc func focusAddressBar(_ sender: Any?) {
        addressBar.beginEditing()
    }

    @objc func focusSearch(_ sender: Any?) {
        guard !isThisMac else { return }
        view.window?.makeFirstResponder(searchField)
    }

    // MARK: Running operations

    /// Runs Core work in the background on the app's shared operation queue and handles undo records, list refresh and error display.
    /// The work and its undo record finish even if the window closes.
    /// With a job, tells the progress window when its turn starts and removes it from the window when done.
    @discardableResult
    func runOperation(renameResult: Bool = false, job: ProgressJob? = nil,
                      _ work: @escaping @Sendable () throws -> OperationResult) async -> OperationResult? {
        let state = self.state
        let outcome: Result<OperationResult, Error> = await state.operations.run {
            defer { job?.finish() }
            job?.begin()
            let result = await Task.detached(priority: .userInitiated) { Result { try work() } }.value
            if case .success(let done) = result { state.pushUndo(done.record) }
            return result
        }
        return finishOperation(outcome, renameResult: renameResult, folders: [])
    }

    /// Applies the result to the view. folders and the result items' folders are reread in the navigation pane too.
    @discardableResult
    private func finishOperation(_ outcome: Result<OperationResult, Error>, renameResult: Bool,
                                 folders: [URL]) -> OperationResult? {
        switch outcome {
        case .success(let result):
            let changed = folders + result.resultURLs.map { $0.deletingLastPathComponent() } + [currentURL]
            state.post(AppState.filesChanged, userInfo: ["folders": changed.filter { !Location.isThisMac($0) }])
            reload(selecting: result.resultURLs, rename: renameResult ? result.resultURLs.first : nil)
            return result
        case .failure(let error):
            // If the user canceled, Core already reverted. Don't report it; just reread the list.
            if error as? FileOperationError != .cancelled { presentOperationError(error) }
            state.post(AppState.filesChanged)
            reload()
            return nil
        }
    }

    /// A system error's own description repeats the alert title ("The operation couldn’t be completed. …").
    /// Show the item and the reason instead, and point to the connection when the server stopped answering.
    static func operationErrorDetail(_ error: Error) -> String {
        let ns = error as NSError
        guard ns.domain == NSPOSIXErrorDomain else { return error.localizedDescription }
        let reason = ns.localizedFailureReason ?? String(cString: strerror(Int32(ns.code)))
        var text = reason
        if let path = ns.userInfo[NSFilePathErrorKey] as? String {
            text = L("“%1$@”: %2$@", URL(fileURLWithPath: path).lastPathComponent, reason)
        }
        let network: Set<Int32> = [ETIMEDOUT, ENOTCONN, ECONNRESET, ECONNABORTED, EHOSTDOWN, EHOSTUNREACH,
                                   ENETDOWN, ENETUNREACH, ENETRESET]
        if network.contains(Int32(ns.code)) {
            text += "\n\n" + L("The server or network stopped responding. Check the connection, then try again.")
        }
        return text
    }

    func presentOperationError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch error as? FileOperationError {
        case .partialDeletion(let deleted, let failed, let reason)?:
            alert.alertStyle = .critical
            alert.messageText = L("Only some items were permanently deleted.")
            let shown = deleted.prefix(10).map { "  \($0.path)" }
            let more = deleted.count > shown.count ? [L("  and %d more", deleted.count - shown.count)] : []
            alert.informativeText = ([L("The operation stopped because “%@” couldn’t be deleted.", failed.lastPathComponent),
                                      L("Reason: %@", reason), "",
                                      deleted.count == 1 ? L("1 item was already deleted and can’t be restored:")
                                          : L("%d items were already deleted and can’t be restored:", deleted.count)]
                                     + shown + more).joined(separator: "\n")
        case .destinationContainsSource(let path)?:
            alert.messageText = L("The destination item with the same name contains the source item.")
            alert.informativeText = L("Replacing or merging “%1$@” would also remove the source, so the operation was stopped. Nothing was changed.\n\nDestination: %2$@",
                                     URL(fileURLWithPath: path).lastPathComponent, path)
        case .destinationInsideSource(let path)?:
            alert.messageText = L("You can’t move or copy a folder into itself or one of its subfolders.")
            alert.informativeText = L("Nothing was changed.\n\nDestination: %@", path)
        default:
            alert.messageText = L("The operation couldn’t be completed.")
            alert.informativeText = Self.operationErrorDetail(error)
        }
        if let window = ConflictDialog.hostWindow(preferring: view.window) {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}

// MARK: - Menu state

extension BrowserViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let selected = fileList.selectedItems
        let hasSelection = !selected.isEmpty && !isThisMac
        guard let action = menuItem.action else { return true }
        switch action {
        case #selector(goBack(_:)): return history.canGoBack
        case #selector(goForward(_:)): return history.canGoForward
        case #selector(goUp(_:)): return canGoUp
        case #selector(openSelection(_:)): return !selected.isEmpty
        case #selector(quickLook(_:)): return hasSelection
        case #selector(openInNewTab(_:)):
            return menuItem.representedObject is URL || selected.contains(where: \.isNavigable) || !isThisMac
        case #selector(cut(_:)), #selector(copy(_:)), #selector(moveToTrash(_:)), #selector(duplicateSelection(_:)),
             #selector(deletePermanently(_:)), #selector(compressSelection(_:)):
            return hasSelection
        case #selector(copyPath(_:)), #selector(revealInFinder(_:)), #selector(showProperties(_:)):
            return !isThisMac || hasSelection
        case #selector(renameSelection(_:)): return selected.count == 1 && !isThisMac
        case #selector(downloadCloudItems(_:)): return canDownloadSelection
        case #selector(freeUpCloudSpace(_:)): return canFreeUpSelection
        case #selector(paste(_:)), #selector(pasteMove(_:)): return ClipboardBridge.canPaste && !isThisMac
        case #selector(newFolder(_:)), #selector(newTextFile(_:)),
             #selector(invertSelection(_:)), #selector(focusSearch(_:)):
            return !isThisMac
        case #selector(extractSelection(_:)): return selected.contains { $0.fileExtension == "zip" }
        case #selector(undo(_:)): return textUndoManager.map(\.canUndo) ?? !state.undoStack.isEmpty
        case #selector(redo(_:)): return textUndoManager.map(\.canRedo) ?? !state.redoStack.isEmpty
        case #selector(togglePin(_:)):
            return menuItem.representedObject is URL || selected.contains(where: \.isNavigable) || !isThisMac
        case #selector(setViewModeFromMenu(_:)):
            menuItem.state = menuItem.tag == viewMode.rawValue ? .on : .off
        case #selector(setSortKeyFromMenu(_:)):
            let index = SortKey.allCases.firstIndex(of: sortOrder.key) ?? 0
            menuItem.state = menuItem.tag == index ? .on : .off
        case #selector(setSortDirectionFromMenu(_:)):
            menuItem.state = (menuItem.tag == 1) == sortOrder.ascending ? .on : .off
        case #selector(toggleHiddenFiles(_:)): menuItem.state = state.showHidden ? .on : .off
        case #selector(toggleExtensions(_:)): menuItem.state = state.showExtensions ? .on : .off
        case #selector(togglePreviewPane(_:)): menuItem.state = previewVisible ? .on : .off
        default: break
        }
        return true
    }
}
