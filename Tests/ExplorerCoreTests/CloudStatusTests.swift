import Foundation
import XCTest
@testable import ExplorerCore

final class CloudStatusTests: TemporaryDirectoryTestCase {
    private func state(_ configure: (inout CloudSyncFlags) -> Void) -> CloudSyncState? {
        var flags = CloudSyncFlags()
        flags.isUbiquitous = true
        flags.download = .current
        configure(&flags)
        return CloudStatusReader.status(from: flags)?.state
    }

    func testNonCloudItemsHaveNoStatus() {
        XCTAssertNil(CloudStatusReader.status(from: CloudSyncFlags()))
    }

    func testDownloadStatusMapsToOnlineOnlyLocalAndSyncing() {
        XCTAssertEqual(state { $0.download = .notDownloaded }, .onlineOnly)
        XCTAssertEqual(state { $0.download = .current }, .local)
        XCTAssertEqual(state { $0.download = .unknown }, .local)
        // A newer version exists in the cloud.
        XCTAssertEqual(state { $0.download = .outdated }, .syncing)
    }

    func testTransfersAreSyncing() {
        XCTAssertEqual(state { $0.isUploading = true }, .syncing)
        XCTAssertEqual(state { $0.isDownloading = true; $0.download = .notDownloaded }, .syncing)
    }

    func testErrorsAndConflictsWinOverEverythingElse() {
        XCTAssertEqual(state { $0.hasConflicts = true; $0.isUploading = true }, .error)
        XCTAssertEqual(state { $0.hasError = true; $0.isExcluded = true }, .error)
        XCTAssertEqual(state { $0.isExcluded = true; $0.isUploading = true }, .excluded)
    }

    func testSharedFlagIsKeptAndOnlySyncingNeedsPolling() {
        var flags = CloudSyncFlags()
        flags.isUbiquitous = true
        flags.download = .notDownloaded
        flags.isShared = true
        let status = CloudStatusReader.status(from: flags)
        XCTAssertEqual(status, CloudStatus(state: .onlineOnly, isShared: true))
        XCTAssertFalse(try XCTUnwrap(status).needsPolling)
        XCTAssertTrue(CloudStatus(state: .syncing).needsPolling)
        XCTAssertFalse(CloudStatus(state: .error).needsPolling)
    }

    func testFolderStateComesFromItsContents() {
        let local = CloudStatus(state: .local, isShared: true)
        XCTAssertEqual(CloudStatusReader.folderStatus(local, fullyLocal: true), local)
        XCTAssertEqual(CloudStatusReader.folderStatus(local, fullyLocal: false),
                       CloudStatus(state: .partiallyOnline, isShared: true))
        // Too large to finish checking: draw nothing rather than guess.
        XCTAssertNil(CloudStatusReader.folderStatus(local, fullyLocal: nil))
        XCTAssertFalse(CloudStatus(state: .partiallyOnline).needsPolling)
    }

    func testFullyLocalScanCountsEntriesAndDoesNotFollowLinks() throws {
        try file("tree/a.txt")
        try file("tree/sub/b.txt")
        let outside = try folder("outside")
        for index in 0..<10 { try file("outside/\(index).txt") }
        try manager.createSymbolicLink(at: root.appendingPathComponent("tree/link"), withDestinationURL: outside)
        let tree = root.appendingPathComponent("tree")
        // tree, a.txt, sub, b.txt and link: the link's 10 targets are not visited.
        XCTAssertEqual(CloudStatusReader.isFullyLocal(tree, limit: 5), true)
        XCTAssertNil(CloudStatusReader.isFullyLocal(tree, limit: 4))
        XCTAssertNil(CloudStatusReader.isFullyLocal(root.appendingPathComponent("missing")))
    }

    func testLocalFilesAreNotCloudItems() throws {
        let source = try file("local.txt")
        XCTAssertFalse(CloudStatusReader.isCloudLocation(root))
        XCTAssertNil(CloudStatusReader.status(of: source))
    }

    func testLoaderDeliversBatchesInOrderThenFinishes() {
        let urls = (0..<5).map { root.appendingPathComponent("\($0)") }
        let loader = CloudStatusLoader { url in
            url.lastPathComponent == "3" ? nil : CloudStatus(state: .local)
        }
        let finished = expectation(description: "finished")
        let received = Locked<[CloudStatusBatch]>([])
        loader.load(urls, batchSize: 2, onBatch: { batch in received.update { $0.append(batch) } },
                    onFinish: { finished.fulfill() })
        wait(for: [finished], timeout: 5)
        let batches = received.value
        XCTAssertEqual(batches.map(\.checked.count), [2, 2, 1])
        XCTAssertEqual(batches.flatMap(\.checked), urls)
        XCTAssertEqual(batches.reduce(0) { $0 + $1.statuses.count }, 4)
        XCTAssertNil(batches[1].statuses[urls[3]])
    }

    func testNewLoadDropsResultsOfTheEarlierOne() {
        let gate = DispatchSemaphore(value: 0)
        let loader = CloudStatusLoader { url in
            if url.lastPathComponent == "old" { gate.wait() }
            return CloudStatus(state: .local)
        }
        let delivered = Locked<[URL]>([])
        loader.load([root.appendingPathComponent("old")], onBatch: { batch in delivered.update { $0 += batch.checked } },
                    onFinish: { XCTFail("cancelled load finished") })
        let finished = expectation(description: "new load finished")
        let fresh = root.appendingPathComponent("new")
        loader.load([fresh], onBatch: { batch in delivered.update { $0 += batch.checked } },
                    onFinish: { finished.fulfill() })
        gate.signal()
        wait(for: [finished], timeout: 5)
        XCTAssertEqual(delivered.value, [fresh])
    }

    func testCancelStopsDelivery() {
        let gate = DispatchSemaphore(value: 0)
        let loader = CloudStatusLoader { _ in gate.wait(); return CloudStatus(state: .local) }
        loader.load([root], onBatch: { _ in XCTFail("batch after cancel") }, onFinish: { XCTFail("finish after cancel") })
        loader.cancel()
        gate.signal()
        let settled = expectation(description: "settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
    }
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.withLock { stored } }
    func update(_ change: (inout Value) -> Void) { lock.withLock { change(&stored) } }
}

final class CloudActionsTests: TemporaryDirectoryTestCase {
    private struct Refused: LocalizedError { var errorDescription: String? { "refused" } }

    func testDownloadWalksFoldersAndRequestsOnlyOnlineOnlyFiles() throws {
        let single = try file("single.cloud")
        try file("folder/a.cloud")
        try file("folder/local.txt")
        try file("folder/deep/b.cloud")
        try manager.createSymbolicLink(at: root.appendingPathComponent("folder/link"), withDestinationURL: try folder("outside"))
        try file("outside/c.cloud")
        var started: [String] = []
        var failures: [CloudActions.Failure] = []
        let count = CloudActions.download([single, root.appendingPathComponent("folder")],
                                          needsDownload: { $0.pathExtension == "cloud" },
                                          start: { started.append($0.lastPathComponent) }, failures: &failures)
        XCTAssertEqual(count, 3)
        // Links are not followed, so outside/c.cloud is not requested.
        XCTAssertEqual(Set(started), ["single.cloud", "a.cloud", "b.cloud"])
        XCTAssertTrue(failures.isEmpty)
    }

    func testDownloadCollectsFailuresAndStopsWhenCancelled() throws {
        let first = try file("first.cloud")
        let second = try file("second.cloud")
        var failures: [CloudActions.Failure] = []
        let count = CloudActions.download([first, second], needsDownload: { _ in true },
                                          start: { if $0 == first { throw Refused() } }, failures: &failures)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(failures.map(\.url), [first])
        XCTAssertEqual(failures.first?.message, "refused")
        var none: [CloudActions.Failure] = []
        XCTAssertEqual(CloudActions.download([first], isCancelled: { true }, needsDownload: { _ in true },
                                             start: { _ in XCTFail("started after cancel") }, failures: &none), 0)
    }

    func testFreeUpSpaceEvictsEachItemAndKeepsGoingAfterARefusal() throws {
        let urls = try ["a", "b", "c"].map { try file($0) }
        var evicted: [URL] = []
        var failures: [CloudActions.Failure] = []
        CloudActions.freeUpSpace(urls, evict: { url in
            if url == urls[1] { throw Refused() }
            evicted.append(url)
        }, failures: &failures)
        XCTAssertEqual(evicted, [urls[0], urls[2]])
        XCTAssertEqual(failures.map(\.url), [urls[1]])
    }

    func testLocalFilesNeedNoDownload() throws {
        XCTAssertFalse(CloudActions.isOnlineOnlyFile(try file("local.txt")))
        XCTAssertFalse(CloudStatusReader.isPlaceholderFile(try file("other.txt")))
        XCTAssertFalse(CloudStatusReader.isPlaceholderFile(root))
        XCTAssertFalse(CloudStatusReader.isPlaceholderFile(root.appendingPathComponent("missing")))
    }

    func testDownloadAndWaitReturnsForLocalFiles() async throws {
        try await CloudActions.downloadAndWait(try file("local.txt"))
    }
}
