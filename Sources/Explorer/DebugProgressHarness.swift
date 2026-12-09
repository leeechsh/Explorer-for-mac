import AppKit
import ExplorerCore

#if DEBUG

/// Harness for checking the progress window. Only in debug builds, and only runs when EXPLORER_PROGRESS_HARNESS is set.
/// Makes big files in a work folder under that folder and runs operations through the real paste and Trash paths.
/// Results go to harness.log and progress window captures to progress-*.png. It does not drive the screen.
/// The last scene closes every Explorer window and checks that the app quits on its own once the work ends (R1).
@MainActor
enum DebugProgressHarness {
    static var isRequested: Bool { ProcessInfo.processInfo.environment["EXPLORER_PROGRESS_HARNESS"] != nil }

    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["EXPLORER_PROGRESS_HARNESS"] else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        Task { @MainActor in await run(in: folder) }
    }

    private static var logURL: URL?
    private static var failures = 0

    private static func log(_ line: String) {
        guard let logURL else { return }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        if !ok { failures += 1 }
        log("\(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    @discardableResult
    private static func wait(_ timeout: Double, _ condition: () -> Bool) async -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < end {
            if condition() { return true }
            await pause(0.05)
        }
        return condition()
    }

    private static var center: FileProgressCenter { .shared }

    /// Whether an error alert appeared. Looks at sheets and modal windows.
    private static var alertShown: Bool {
        NSApp.modalWindow != nil || NSApp.windows.contains { $0.attachedSheet != nil }
    }

    private static func contents(_ url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
    }

    private static func makeFiles(in folder: URL, count: Int, megabytes: Int, prefix: String) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var chunk = Data(count: 16 << 20)
        chunk.withUnsafeMutableBytes { buffer in
            for i in stride(from: 0, to: buffer.count, by: 8) { buffer.storeBytes(of: UInt64.random(in: 0...UInt64.max), toByteOffset: i, as: UInt64.self) }
        }
        var urls: [URL] = []
        for index in 1...count {
            let url = folder.appendingPathComponent("\(prefix) \(index).bin")
            fm.createFile(atPath: url.path, contents: nil)
            let handle = try FileHandle(forWritingTo: url)
            for _ in 0..<(megabytes / 16) { handle.write(chunk) }
            try handle.close()
            urls.append(url)
        }
        return urls
    }

    private static func run(in folder: URL) async {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        logURL = folder.appendingPathComponent("harness.log")
        try? fm.removeItem(at: logURL!)
        let work = folder.appendingPathComponent("work", isDirectory: true)
        try? fm.removeItem(at: work)
        log("harness start \(Date())")

        await pause(1.2)
        guard let window = NSApp.windows.first(where: { $0.browserTabs != nil }),
              let browser = window.browserTabs?.selectedBrowser else {
            log("FAIL no browser window")
            NSApp.terminate(nil)
            return
        }
        // With EXPLORER_PROGRESS_HARNESS_SCENES set, only the named scenes run instead of the big file scenes.
        if let scenes = ProcessInfo.processInfo.environment["EXPLORER_PROGRESS_HARNESS_SCENES"] {
            let names = Set(scenes.split(separator: ",").map(String.init))
            if names.contains("conflict") { await conflictCancelScenes(browser: browser, window: window, work: work) }
            if names.contains("queue80") { await queueLoadScene() }
            log("summary failures=\(failures)")
            try? fm.removeItem(at: work)
            NSApp.terminate(nil)
            return
        }
        let big: [URL], small: [URL], trashable: [URL]
        do {
            big = try makeFiles(in: work.appendingPathComponent("Source"), count: 6, megabytes: 512, prefix: "Big file")
            small = try makeFiles(in: work.appendingPathComponent("Small source"), count: 1, megabytes: 16, prefix: "Small file")
            trashable = try makeFiles(in: work.appendingPathComponent("Trash source"), count: 3, megabytes: 16, prefix: "File to trash")
        } catch {
            log("FAIL setup \(error)")
            NSApp.terminate(nil)
            return
        }
        let target = work.appendingPathComponent("Target", isDirectory: true)
        try? fm.createDirectory(at: target, withIntermediateDirectories: true)
        browser.navigate(to: work)
        await pause(0.5)

        check("Progress menu off with no work", menuEnabled == false, "\(String(describing: menuEnabled))")
        checkMonotonicPercent()

        // 1. Short operations don't show the window.
        var everShown = false
        let shortDone = Flag()
        let shortTask = Task {
            let ok = await browser.performTransfer(small, to: target, move: false)
            shortDone.value = true
            return ok
        }
        while !shortDone.value {
            everShown = everShown || center.isPanelVisible
            await pause(0.02)
        }
        await pause(0.8)
        everShown = everShown || center.isPanelVisible
        let shortOK = await shortTask.value
        check("Short operation shows no window", shortOK && !everShown && !center.isPanelVisible,
              "result=\(shortOK) shown=\(everShown)")
        try? fm.removeItem(at: target.appendingPathComponent(small[0].lastPathComponent))

        // 2. A big file copy shows progress after 0.5 s and closes when done.
        let copyTask = Task { await browser.performTransfer(big, to: target, move: false) }
        let started = ProcessInfo.processInfo.systemUptime
        let appeared = await wait(10) { center.isPanelVisible }
        let delay = ProcessInfo.processInfo.systemUptime - started
        check("Progress menu on during work", menuEnabled == true)
        await wait(5) { (center.jobs.first?.snapshot?.completedBytes ?? 0) > 0 }
        let snapshot = center.jobs.first?.snapshot
        check("Big copy shows progress window", appeared && delay >= FileProgressCenter.showDelay,
              String(format: "shown after %.2fs, %@", delay, snapshot.map { "\($0.completedBytes)/\($0.totalBytes) B, \($0.currentName)" } ?? "no value"))
        if let panel = center.panelWindow {
            await pause(0.4)
            capture(panel, folder.appendingPathComponent("progress-light.png"))
            NSApp.appearance = NSAppearance(named: .darkAqua)
            await pause(0.4)
            capture(panel, folder.appendingPathComponent("progress-dark.png"))
            NSApp.appearance = NSAppearance(named: .aqua)
        }
        let copied = await copyTask.value
        await wait(1) { !center.isPanelVisible }
        check("Window closes after big copy", copied && !center.isPanelVisible && contents(target).count == big.count,
              "\(contents(target).count) target items")
        for name in contents(target) { try? fm.removeItem(at: target.appendingPathComponent(name)) }

        // 3. Canceling rolls back and shows no alert. The Trash operation waiting in the queue is canceled too.
        let before = contents(target)
        let cancelTask = Task { await browser.performTransfer(big, to: target, move: false) }
        await wait(10) { center.isPanelVisible && (center.jobs.first?.snapshot?.completedBytes ?? 0) > 0 }
        browser.trash(trashable)
        await wait(2) { center.jobs.count == 2 }
        let progressed = center.jobs.first?.snapshot?.completedBytes ?? 0
        center.jobs.last?.cancel()
        await pause(0.3)
        capture(center.panelWindow, folder.appendingPathComponent("progress-cancel-light.png"))
        center.jobs.first?.cancel()
        let cancelled = await cancelTask.value
        await wait(5) { center.jobs.isEmpty }
        await pause(0.5)
        check("Cancel rolls back", !cancelled && contents(target) == before && contents(big[0].deletingLastPathComponent()).count == big.count,
              "\(progressed) B copied before cancel, target \(contents(target))")
        check("Waiting Trash operation canceled", trashable.allSatisfy { fm.fileExists(atPath: $0.path) })
        check("Cancel shows no error alert", !alertShown)
        check("Window closes after cancel", !center.isPanelVisible)

        // 4. Several queued operations stack in one window.
        let second = work.appendingPathComponent("Target 2", isDirectory: true)
        try? fm.createDirectory(at: second, withIntermediateDirectories: true)
        let queued = [
            Task { await browser.performTransfer(Array(big.prefix(3)), to: target, move: false) },
            Task { await browser.performTransfer(Array(big.suffix(3)), to: second, move: false) },
        ]
        browser.trash(trashable)
        await wait(10) { center.isPanelVisible }
        await pause(0.3)
        let rows = center.debugPanel?.debugRows.count ?? 0
        check("Several queued operations shown", center.jobs.count == 3 && rows == 3, "\(center.jobs.count) jobs, \(rows) rows")
        let stackRows = center.debugPanel?.debugRows ?? []
        let heights = stackRows.map { $0.frame.height }
        check("Waiting rows shorter than running row", heights.count == 3 && heights[1] < heights[0] - 20 && heights[2] < heights[0] - 20,
              "heights \(heights.map { Int($0) })")
        capture(center.panelWindow, folder.appendingPathComponent("progress-queue-light.png"))
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await pause(0.4)
        capture(center.panelWindow, folder.appendingPathComponent("progress-queue-dark.png"))
        NSApp.appearance = NSAppearance(named: .aqua)
        for task in queued { _ = await task.value }
        await wait(10) { center.jobs.isEmpty }
        check("All queued operations done", contents(target).count == 3 && contents(second).count == 3
              && !trashable.contains { fm.fileExists(atPath: $0.path) })
        for name in contents(target) { try? fm.removeItem(at: target.appendingPathComponent(name)) }

        // 5. Closing the last Explorer window keeps the progress window, and the app quits when the work ends (R1).
        let lastTask = Task { await browser.performTransfer(big, to: target, move: false) }
        await wait(10) { center.isPanelVisible }
        for window in NSApp.windows where window.browserTabs != nil { window.close() }
        await pause(0.5)
        let browsersLeft = NSApp.windows.filter { $0.isVisible && $0.browserTabs != nil }.count
        check("Progress window stays after last window closes", browsersLeft == 0 && center.isPanelVisible && !center.jobs.isEmpty,
              "\(browsersLeft) Explorer windows")
        check("Progress window shows quit when done", center.quitsWhenDone)
        capture(center.panelWindow, folder.appendingPathComponent("progress-quit-light.png"))
        // Reopen the closed window from the Window menu. Works without an Explorer window.
        center.panelWindow?.performClose(nil)
        await pause(0.6)
        let hidden = !center.isPanelVisible
        if let item = menuItem { NSApp.sendAction(item.action!, to: item.target, from: item) }
        let reopened = center.panelWindow?.frame.height ?? 0
        check("Closed progress window reopens from menu", hidden && center.isPanelVisible && reopened > 100,
              "window height \(Int(reopened))")
        log("summary failures=\(failures)")
        log("waiting for app to quit after last job")
        _ = await lastTask.value
        // Reached only if the app does not quit on its own.
        await pause(3)
        log("FAIL app did not quit after last job")
        NSApp.terminate(nil)
    }

    private final class Flag: @unchecked Sendable { var value = false }

    /// Checks that canceling in the progress window while a conflict question is up closes the question and later work continues (P-M1).
    /// Covers both asking in a sheet and asking in a standalone modal when there is no window to attach to.
    private static func conflictCancelScenes(browser: BrowserViewController, window: NSWindow, work: URL) async {
        let fm = FileManager.default
        for modal in [false, true] {
            let label = modal ? "Modal" : "Sheet"
            let root = work.appendingPathComponent("Conflict \(label)", isDirectory: true)
            let source = root.appendingPathComponent("Source", isDirectory: true)
            let destination = root.appendingPathComponent("Target", isDirectory: true)
            try? fm.createDirectory(at: source, withIntermediateDirectories: true)
            try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
            let src = source.appendingPathComponent("Same name.txt")
            let dst = destination.appendingPathComponent("Same name.txt")
            try? Data("source".utf8).write(to: src)
            try? Data("target".utf8).write(to: dst)

            // For the modal case, attach another sheet to the Explorer window first so the question has no window to attach to.
            let blocker = NSAlert()
            blocker.messageText = "Sheet attached by the harness"
            if modal { blocker.beginSheetModal(for: window) { _ in } }

            // When the question appears, show the progress window and press that row's cancel button.
            // This Task does not run while a standalone modal runs, so use a common-modes timer.
            let questionShown = Flag(), fired = Flag()
            let timer = Timer(timeInterval: 0.1, repeats: true) { timer in
                MainActor.assumeIsolated {
                    let showing = modal ? NSApp.modalWindow != nil : window.attachedSheet != nil
                    guard showing, center.jobs.first?.phase == .preparing else { return }
                    questionShown.value = true
                    center.showNow()
                    (center.debugPanel?.debugRows.first as? ProgressRowView)?.debugPressCancel()
                    fired.value = true
                    timer.invalidate()
                }
            }
            RunLoop.main.add(timer, forMode: .common)

            let done = Flag(), follow = Flag()
            Task {
                _ = await browser.performTransfer([src], to: destination, move: true)
                done.value = true
            }
            let asked = await wait(5) { fired.value }
            timer.invalidate()
            Task {
                _ = await browser.runOperation { try FileOperations.createFile(in: root, baseName: "Later work.txt") }
                follow.value = true
            }
            let finished = await wait(3) { done.value && follow.value }
            if modal, let sheet = window.attachedSheet { window.endSheet(sheet) }
            let questionGone = modal ? NSApp.modalWindow == nil : window.attachedSheet == nil
            check("\(label) progress cancel during question", asked && questionShown.value && questionGone && finished
                  && browser.state.operations.pendingCount == 0 && center.jobs.isEmpty,
                  "question \(questionShown.value) closed \(questionGone) move done \(done.value) later work \(follow.value) "
                  + "waiting \(browser.state.operations.pendingCount) jobs \(center.jobs.count)")
            let srcText = (try? String(contentsOf: src)) ?? "missing"
            let dstText = (try? String(contentsOf: dst)) ?? "missing"
            check("\(label) source and target kept after cancel", srcText == "source" && dstText == "target"
                  && fm.fileExists(atPath: root.appendingPathComponent("Later work.txt").path),
                  "source \(srcText) target \(dstText)")
            check("\(label) cancel shows no error alert", !alertShown)
            // If the question is still up, close it for the next scene.
            for _ in 0..<5 where !(done.value && follow.value) {
                if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
                if NSApp.modalWindow != nil { NSApp.stopModal(withCode: .cancel) }
                await wait(1) { done.value && follow.value }
            }
        }
    }

    /// Measures window height and synchronous main thread time with 80 queued operations (P-M2).
    private static func queueLoadScene() async {
        let url = URL(fileURLWithPath: "/tmp/harness-a")
        let snapshot = OperationProgressSnapshot(totalItems: 10, completedItems: 3, totalBytes: 1000,
                                                 completedBytes: 300, currentName: "a")
        var t0 = ProcessInfo.processInfo.systemUptime
        let jobs = (0..<80).map { _ in center.track(.copy, sources: [url], destination: url) }
        jobs[0].begin()
        center.showNow()
        let trackSeconds = ProcessInfo.processInfo.systemUptime - t0
        await pause(0.3)
        let height = center.panelWindow?.frame.height ?? 0
        let screen = center.panelWindow?.screen?.visibleFrame.height ?? 0
        if let scroll = center.debugPanel?.debugScrollView, let document = scroll.documentView {
            let visible = scroll.contentView.bounds.height
            document.scroll(NSPoint(x: 0, y: document.frame.height - visible))
            let bottom = scroll.contentView.bounds.maxY
            let lastRow = center.debugPanel?.debugRows.last.map { $0.convert($0.bounds, to: document).maxY } ?? 0
            check("80-operation row list scrolls", document.frame.height > visible && abs(bottom - lastRow) < 1,
                  "list \(Int(document.frame.height)) visible \(Int(visible)) end \(Int(bottom)) last row \(Int(lastRow))")
            document.scroll(.zero)
        }
        capture(center.panelWindow, URL(fileURLWithPath: logURL!.deletingLastPathComponent().path)
            .appendingPathComponent("progress-queue80.png"))

        // When the first operation's progress value arrives 100 times.
        t0 = ProcessInfo.processInfo.systemUptime
        for step in 0..<100 {
            var next = snapshot
            next.completedBytes = Int64(step * 10)
            center.debugDeliver(jobs[0], next)
        }
        center.debugPanel?.debugFlushResize()
        let deliverSeconds = ProcessInfo.processInfo.systemUptime - t0
        // One 0.25 s timer tick.
        t0 = ProcessInfo.processInfo.systemUptime
        center.debugTick()
        let tickSeconds = ProcessInfo.processInfo.systemUptime - t0

        // Same load as in the review: each row starts, cancels and ends in turn.
        t0 = ProcessInfo.processInfo.systemUptime
        for job in jobs { job.begin(); job.cancel(); job.finish() }
        center.debugPanel?.debugFlushResize()
        let cycleSeconds = ProcessInfo.processInfo.systemUptime - t0
        await wait(3) { center.jobs.isEmpty && !center.isPanelVisible }
        log(String(format: "MEASURE queue80 height=%.0f screen=%.0f track+show=%.4fs deliver100=%.4fs tick=%.4fs cycle80=%.4fs",
                   height, screen, trackSeconds, deliverSeconds, tickSeconds, cycleSeconds))
        check("80-operation window height capped", height <= 520 && height < screen, "height \(Int(height))")
        check("80-operation window closes after cleanup", center.jobs.isEmpty && !center.isPanelVisible)
    }

    private static var menuItem: NSMenuItem? {
        func find(_ menu: NSMenu?) -> NSMenuItem? {
            for item in menu?.items ?? [] {
                if item.action == #selector(AppDelegate.showFileProgress(_:)) { return item }
                if let found = find(item.submenu) { return found }
            }
            return nil
        }
        return find(NSApp.mainMenu)
    }

    private static var menuEnabled: Bool? {
        menuItem.map { AppDelegate.shared.validateMenuItem($0) }
    }

    /// Checks the shown percentage never drops when the total grows as batches are added, as in duplicating. Shows no window.
    private static func checkMonotonicPercent() {
        let job = center.track(.duplicate, sources: [URL(fileURLWithPath: "/tmp/a")])
        func snap(_ done: Int64, _ total: Int64) -> OperationProgressSnapshot {
            OperationProgressSnapshot(totalItems: 2, completedItems: 1, totalBytes: total, completedBytes: done, currentName: "a")
        }
        job.debugApply(snap(50, 100))
        let first = job.shownFraction
        job.debugApply(snap(100, 400))
        let afterGrow = job.shownFraction
        job.debugApply(snap(300, 400))
        let later = job.shownFraction
        job.finish()
        check("Percentage rises monotonically as total grows", first == 0.5 && afterGrow == 0.5 && later == 0.75,
              "\(first) → \(afterGrow) → \(later)")
    }

    private static func capture(_ window: NSWindow?, _ url: URL) {
        guard let window, let root = window.contentView?.superview ?? window.contentView,
              let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
