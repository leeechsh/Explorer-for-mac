import AppKit
import ExplorerCore

/// One conflict question. source is the source item (for a folder merge, an item inside it); target is the existing item.
struct ConflictQuestion: Sendable {
    let source: URL
    let target: URL
}

/// Result of looking ahead at one paste or drop source with the same rules as Core.
struct ConflictCandidate: Sendable {
    enum Kind: Sendable {
        /// Copy or move within the same folder (F9). Not a conflict.
        case sameFolder
        case noConflict
        /// Two files, or a file and a folder, clash. Asked once per source.
        case item
        /// Two folders merge like Windows. Each clashing item inside is asked about.
        case merge([ConflictQuestion])
    }
    let source: URL
    let target: URL
    let kind: Kind
}

/// Work to hand to Core. Top-level sources answered with Skip are removed from sources.
struct ConflictPlan {
    let sources: [URL]
    let resolver: ConflictResolver
}

/// Core's conflict callback. Looks up the decision made in advance by target path.
/// Core asks about a target path only once per operation. From the second same-name source on, it keeps both without asking.
/// Conflicts not foreseen (files created during the operation and so on) hold the background thread and ask with the dialog.
final class ConflictResolver: @unchecked Sendable {
    private let lock = NSLock()
    private var decisions: [String: ConflictPolicy] = [:]
    private var applyToRest: ConflictPolicy?
    private let destination: URL
    private let move: Bool
    private weak var window: NSWindow?
    /// The progress window job. Canceling closes any open question.
    private let job: ProgressJob?
    private let ticket: ProgressTicket?

    init(destination: URL, move: Bool, window: NSWindow?, job: ProgressJob?) {
        self.destination = destination
        self.move = move
        self.window = window
        self.job = job
        ticket = job?.ticket
    }

    func record(_ policy: ConflictPolicy, for target: URL) {
        lock.withLock { decisions[Location.key(target)] = policy }
    }

    func setApplyToRest(_ policy: ConflictPolicy) {
        lock.withLock { applyToRest = policy }
    }

    var restPolicy: ConflictPolicy? { lock.withLock { applyToRest } }

    /// Called by Core in the background.
    func policy(for target: URL) -> ConflictPolicy {
        let known: ConflictPolicy? = lock.withLock { decisions[Location.key(target)] ?? applyToRest }
        if let known { return known }
        guard !Thread.isMainThread else { return .keepBoth }
        // If already canceled, don't ask. Core sees the cancel soon and reverts.
        if ticket?.isCancelled == true { return .skip }
        let semaphore = DispatchSemaphore(value: 0)
        let box = AnswerBox()
        let destination = destination, move = move
        let window = self.window, job = self.job
        Task { @MainActor in
            box.answer = await ConflictDialog.ask(source: target, target: target, remaining: 1, inProgress: true,
                                                  destination: destination, move: move, window: window, job: job)
            semaphore.signal()
        }
        semaphore.wait()
        // The operation is already running and cannot be canceled, so skip this item.
        let policy = box.answer?.policy ?? .skip
        record(policy, for: target)
        if box.answer?.applyToAll ?? true { setApplyToRest(policy) }
        return policy
    }

    private final class AnswerBox: @unchecked Sendable {
        var answer: (policy: ConflictPolicy, applyToAll: Bool)?
    }
}

/// F8 name conflict dialog. Asks per conflicting item; with "Apply to all items" on, the same decision covers the rest.
@MainActor
enum ConflictDialog {
    /// Looks at sources with the same rules as Core. Finds conflicts inside folder merges too, so call it in the background.
    nonisolated static func scan(_ sources: [URL], to destination: URL) -> [ConflictCandidate] {
        let destKey = Location.key(destination)
        return sources.map { source in
            let target = destination.appendingPathComponent(source.lastPathComponent)
            if Location.key(source.deletingLastPathComponent()) == destKey {
                return ConflictCandidate(source: source, target: target, kind: .sameFolder)
            }
            guard exists(target) else { return ConflictCandidate(source: source, target: target, kind: .noConflict) }
            if isWholeDirectory(source), isWholeDirectory(target), Location.key(source) != Location.key(target) {
                return ConflictCandidate(source: source, target: target, kind: .merge(mergeConflicts(source, into: target)))
            }
            return ConflictCandidate(source: source, target: target, kind: .item)
        }
    }

    /// Whether the target folder's volume is case-sensitive. Core uses this to decide whether names match.
    nonisolated static func isCaseSensitive(_ destination: URL) -> Bool {
        (try? destination.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames) == true
    }

    private nonisolated static func mergeConflicts(_ source: URL, into target: URL) -> [ConflictQuestion] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: source.path)) ?? []).sorted()
        var result: [ConflictQuestion] = []
        for name in names {
            let child = source.appendingPathComponent(name)
            let childTarget = target.appendingPathComponent(name)
            guard exists(childTarget) else { continue }
            if isWholeDirectory(child), isWholeDirectory(childTarget) {
                result += mergeConflicts(child, into: childTarget)
            } else {
                result.append(ConflictQuestion(source: child, target: childTarget))
            }
        }
        return result
    }

    private nonisolated static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    /// Packages (.app and so on) are treated as files.
    private nonisolated static func isWholeDirectory(_ url: URL) -> Bool {
        let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        guard type == .typeDirectory else { return false }
        return (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) != true
    }

    /// Asks for each source in turn. nil if canceled, including when the job is canceled in the progress window.
    /// With several same-name sources, Core asks only about the first and keeps both for the rest, so only the first remaining one is asked.
    /// A top-level source answered with Skip leaves the operation, and the next same-name source takes its place.
    static func plan(_ candidates: [ConflictCandidate], destination: URL, move: Bool, caseSensitive: Bool,
                     window: NSWindow?, job: ProgressJob? = nil) async -> ConflictPlan? {
        let resolver = ConflictResolver(destination: destination, move: move, window: window, job: job)
        var remaining = candidates.reduce(0) { count, candidate in
            switch candidate.kind {
            case .item: return count + 1
            case .merge(let questions): return count + questions.count
            default: return count
            }
        }
        var claimed = Set<String>()
        var sources: [URL] = []
        for candidate in candidates {
            let normalized = candidate.source.lastPathComponent.precomposedStringWithCanonicalMapping
            let name = caseSensitive ? normalized : normalized.lowercased()
            switch candidate.kind {
            case .sameFolder, .noConflict:
                // Core counts the names of sources in the same folder as used names too.
                claimed.insert(name)
                sources.append(candidate.source)
            case .item:
                defer { remaining -= 1 }
                if claimed.contains(name) { sources.append(candidate.source); continue }
                guard let policy = await decide(ConflictQuestion(source: candidate.source, target: candidate.target),
                                                remaining: remaining, resolver: resolver, destination: destination,
                                                move: move, window: window, job: job) else { return nil }
                if policy == .skip { continue }
                resolver.record(policy, for: candidate.target)
                claimed.insert(name)
                sources.append(candidate.source)
            case .merge(let questions):
                if !claimed.insert(name).inserted {
                    remaining -= questions.count
                    sources.append(candidate.source)
                    continue
                }
                for question in questions {
                    defer { remaining -= 1 }
                    guard let policy = await decide(question, remaining: remaining, resolver: resolver,
                                                    destination: destination, move: move,
                                                    window: window, job: job) else { return nil }
                    resolver.record(policy, for: question.target)
                }
                sources.append(candidate.source)
            }
        }
        return ConflictPlan(sources: sources, resolver: resolver)
    }

    private static func decide(_ question: ConflictQuestion, remaining: Int, resolver: ConflictResolver,
                               destination: URL, move: Bool, window: NSWindow?, job: ProgressJob?) async -> ConflictPolicy? {
        if job?.isCancelled == true { return nil }
        if let policy = resolver.restPolicy { return policy }
        guard let answer = await ask(source: question.source, target: question.target, remaining: remaining,
                                     inProgress: false, destination: destination, move: move, window: window,
                                     job: job) else { return nil }
        if answer.applyToAll { resolver.setApplyToRest(answer.policy) }
        return answer.policy
    }

    /// Window to attach question and error sheets to. If the requesting window closed, another open Explorer window is used.
    /// Closed windows are never shown again. nil when no window is available, and the question becomes a standalone modal alert (R3).
    static func hostWindow(preferring window: NSWindow?) -> NSWindow? {
        func isOpen(_ window: NSWindow) -> Bool {
            guard let tabs = window.browserTabs else { return false }
            return !tabs.isClosed
        }
        if let window, isOpen(window), window.attachedSheet == nil { return window }
        let others = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 } + NSApp.orderedWindows
        return others.first { $0.isVisible && isOpen($0) && $0.attachedSheet == nil }
    }

    /// Question about one item. remaining is the number of conflicts left, including this one.
    /// With inProgress the operation has started and cannot be canceled, so the rest are skipped instead.
    /// Canceling the job in the progress window closes the open question and answers "Cancel" (P-M1).
    static func ask(source: URL, target: URL, remaining: Int, inProgress: Bool, destination: URL, move: Bool,
                    window: NSWindow?, job: ProgressJob? = nil) async -> (policy: ConflictPolicy, applyToAll: Bool)? {
        if job?.isCancelled == true { return nil }
        let alert = NSAlert()
        alert.alertStyle = .warning
        let relative = target.path.hasPrefix(destination.path + "/")
            ? String(target.path.dropFirst(destination.path.count + 1)) : target.lastPathComponent
        alert.messageText = L("The destination folder already contains an item named “%@”.", relative)
        var lines = [move ? L("Moving to “%@”. What would you like to do?", destination.lastPathComponent)
                          : L("Copying to “%@”. What would you like to do?", destination.lastPathComponent)]
        if source != target { lines.append(L("Source: %@", source.path)) }
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: L("Replace"))
        alert.addButton(withTitle: L("Skip"))
        alert.addButton(withTitle: L("Keep Both"))
        alert.addButton(withTitle: inProgress ? L("Skip the Rest") : L("Cancel"))
        alert.buttons[3].keyEquivalent = "\u{1b}"
        if remaining > 1 {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = L("Apply to all %d remaining conflicts", remaining)
            alert.suppressionButton?.state = .off
        }

        job?.cancelHandler = { [weak alert] in
            guard let panel = alert?.window else { return }
            if let parent = panel.sheetParent {
                parent.endSheet(panel, returnCode: .cancel)
            } else if NSApp.modalWindow === panel {
                NSApp.stopModal(withCode: .cancel)
                // If called outside an event (from a timer and so on), the modal loop won't stop until the next event, so post one.
                if let wake = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                                 timestamp: 0, windowNumber: 0, context: nil,
                                                 subtype: 0, data1: 0, data2: 0) {
                    NSApp.postEvent(wake, atStart: false)
                }
            }
        }
        defer { job?.cancelHandler = nil }
        let response: NSApplication.ModalResponse
        if let host = hostWindow(preferring: window) {
            response = await alert.beginSheetModal(for: host)
        } else {
            response = alert.runModal()
        }
        if job?.isCancelled == true { return nil }
        let applyToAll = alert.suppressionButton?.state == .on && remaining > 1
        switch response {
        case .alertFirstButtonReturn: return (.replace, applyToAll)
        case .alertSecondButtonReturn: return (.skip, applyToAll)
        case .alertThirdButtonReturn: return (.keepBoth, applyToAll)
        default: return nil
        }
    }
}
