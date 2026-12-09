import Foundation
import XCTest
@testable import ExplorerCore

final class NetworkSharesTests: TemporaryDirectoryTestCase {
    func share(_ kind: NetworkShare.Kind = .nfs, host: String = "server", remote: String = "/export",
               local: String? = nil, readOnly: Bool = true) -> NetworkShare {
        NetworkShare(name: "Data", kind: kind, host: host, remotePath: remote,
                     localPath: local ?? root.appendingPathComponent("mnt").path, readOnly: readOnly)
    }

    // MARK: Model and validation

    func testNewLocationsMountInVolumesUnderHome() {
        XCTAssertEqual(NetworkShare.defaultLocalPath(for: "Team share"), "~/Volumes/Team share")
        XCTAssertEqual(NetworkShare.defaultLocalPath(for: "a/b:c"), "~/Volumes/a-b-c")
        XCTAssertEqual(NetworkShare.defaultLocalPath(for: ".."), "~/Volumes/Network")
        let share = NetworkShare(name: "Docs", kind: .smb, host: "nas", remotePath: "/Docs")
        XCTAssertEqual(share.mountPoint, NSHomeDirectory() + "/Volumes/Docs")
        XCTAssertTrue(share.isBrowsable)
        XCTAssertFalse(self.share(local: "/private/var/mnt/data").isBrowsable)
        XCTAssertTrue(self.share(local: "/Volumes/data").isBrowsable)
    }

    func testFoldersInTmpAreSpelledAsTheKernelRecordsThem() {
        var tmp = share()
        tmp.localPath = "/tmp/net"
        XCTAssertEqual(tmp.mountPoint, "/private/tmp/net")
        tmp.localPath = "/tmpfiles/net"
        XCTAssertEqual(tmp.mountPoint, "/tmpfiles/net")
        let mount = VolumeLister.MountEntry(path: "/private/tmp/net", type: "nfs", flags: 0, source: "server:/export")
        tmp.localPath = "/tmp/net"
        XCTAssertTrue(tmp.matches(mount, sessions: NetworkSessionStore(directory: URL(fileURLWithPath: "/nonexistent"))))
    }

    func testSourcesMatchWhatTheSystemReports() {
        XCTAssertEqual(share().source, "server:/export")
        var ssh = share(.sshfs)
        ssh.user = "me"
        XCTAssertEqual(ssh.source, "me@server:/export")
    }

    func testValidationRejectsBadFields() {
        var s = share()
        XCTAssertNil(s.validate())
        s.name = " "; XCTAssertEqual(s.validate(), .missingName); s.name = "Data"
        s.host = "bad host"; XCTAssertEqual(s.validate(), .invalidHost); s.host = "-x"; XCTAssertEqual(s.validate(), .invalidHost)
        s.host = "server"
        s.port = 0; XCTAssertEqual(s.validate(), .invalidPort); s.port = 70000; XCTAssertEqual(s.validate(), .invalidPort)
        s.port = 2049
        s.user = "a b"; XCTAssertEqual(s.validate(), .invalidUser); s.user = nil
        s.remotePath = "export"; XCTAssertEqual(s.validate(), .invalidRemotePath); s.remotePath = "/export"
        for bad in ["relative", "/", "/a/", "/a//b", "/a/../b", "/a/./b"] {
            s.localPath = bad
            XCTAssertEqual(s.validate(), .invalidLocalPath, bad)
        }
        XCTAssertEqual(share(.smb, remote: "/").validate(), .missingShareName)
        var ssh = share(.sshfs)
        ssh.sshKey = "relative/key"; XCTAssertEqual(ssh.validate(), .invalidKeyPath)
        ssh.sshKey = "/keys/a,b"; XCTAssertEqual(ssh.validate(), .invalidKeyPath)
        ssh.sshKey = "~/.ssh/id_ed25519"; XCTAssertNil(ssh.validate())
    }

    func testListValidationFindsTwoLocationsOnOneFolder() {
        let a = share(), b = share()
        XCTAssertEqual(NetworkShare.validate([a, b])?.1, .duplicateLocalPath)
        XCTAssertEqual(NetworkShare.validate([a, b])?.0, b.id)
        XCTAssertNil(NetworkShare.validate([a, share(local: "/Volumes/other")]))
    }

    // MARK: Store

    func testStoreSavesPrivatelyAndReloads() throws {
        let url = root.appendingPathComponent("support/network-locations.json")
        let store = NetworkShareStore(fileURL: url)
        XCTAssertFalse(store.isDamaged)
        XCTAssertEqual(store.shares, [])
        let saved = [share(), share(.smb, remote: "/Docs", local: "/Volumes/Docs")]
        try store.save(saved)
        XCTAssertEqual(NetworkShareStore(fileURL: url).shares, saved)
        let mode = try XCTUnwrap(manager.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
        XCTAssertEqual(mode & 0o777, 0o600)
        XCTAssertThrowsError(try store.save([share(), share()]))
        XCTAssertEqual(NetworkShareStore(fileURL: url).shares, saved)
    }

    func testDamagedStoreIsNeverOverwritten() throws {
        let url = try file("network-locations.json", "{ not json")
        let store = NetworkShareStore(fileURL: url)
        XCTAssertTrue(store.isDamaged)
        XCTAssertThrowsError(try store.save([share()])) { XCTAssertEqual($0 as? NetworkShareStore.StoreError, .unreadable) }
        XCTAssertEqual(try text(url), "{ not json")
    }

    func testAddingSkipsFoldersAlreadyUsed() throws {
        let store = NetworkShareStore(fileURL: root.appendingPathComponent("n.json"))
        let first = share()
        try store.save([first])
        XCTAssertEqual(try store.add([share(), share(local: "/Volumes/new"), share(local: "/Volumes/new")]), 1)
        XCTAssertEqual(store.shares.map(\.mountPoint), [first.mountPoint, "/Volumes/new"])
        XCTAssertEqual(try store.add([share()]), 0)
    }

    // MARK: MountBar import

    func testMountBarImportMapsFieldsAndDropsReservedPortMode() throws {
        let id = UUID()
        let json = """
        [{"id":"\(id.uuidString)","name":"Project","proto":"NFS","host":"10.0.0.2","remote":"/srv/p",
          "local":"/private/var/mnt/p","reserved":true,"group":"G","rw":false,"auto":false},
         {"id":"x","name":"Home","proto":"SSHFS","host":"box","user":"me","port":"2222","remote":"/home/me",
          "local":"~/Volumes/box","key":"~/.ssh/id","rw":true,"follow":true,"fskit":true},
         {"name":"Docs","proto":"SMB","host":"nas","remote":"/Docs","local":"/Volumes/Docs","key":"~/.ssh/id","follow":true},
         {"name":"Broken","proto":"FTP","host":"x","remote":"/","local":"/Volumes/x"},
         {"name":"No path","proto":"NFS","host":"x","remote":"/a","local":"relative"}]
        """
        let url = try file("shares.json", json)
        let shares = try MountBarImport.shares(from: url)
        XCTAssertEqual(shares.map(\.name), ["Project", "Home", "Docs"])
        let project = shares[0]
        XCTAssertEqual(project.id, id)
        XCTAssertEqual(project.kind, .nfs)
        XCTAssertEqual(project.localPath, "/private/var/mnt/p")
        XCTAssertEqual(project.group, "G")
        XCTAssertTrue(project.readOnly)
        XCTAssertFalse(project.isBrowsable)
        let home = shares[1]
        XCTAssertEqual([home.kind == .sshfs, home.readOnly, home.followSymlinks, home.usesFSKit], [true, false, true, true])
        XCTAssertEqual(home.port, 2222)
        XCTAssertEqual(home.user, "me")
        XCTAssertEqual(home.sshKey, "~/.ssh/id")
        let docs = shares[2]
        XCTAssertNil(docs.sshKey, "SSH settings only apply to SSHFS")
        XCTAssertFalse(docs.followSymlinks)
    }

    // MARK: Mount state

    typealias Mount = VolumeLister.MountEntry
    let rdonly = UInt32(MNT_RDONLY)

    func sessions() -> NetworkSessionStore { NetworkSessionStore(directory: root.appendingPathComponent("sessions")) }

    func testNFSStateComesFromTheMountTable() {
        let s = share(local: "/Volumes/data")
        let store = sessions()
        XCTAssertEqual(s.state(in: [], sessions: store), .disconnected)
        XCTAssertEqual(s.state(in: [Mount(path: "/Volumes/data", type: "nfs", flags: rdonly, source: "server:/export")],
                               sessions: store), .connected(readOnly: true))
        XCTAssertEqual(s.state(in: [Mount(path: "/Volumes/data", type: "nfs", flags: 0, source: "server:/export")],
                               sessions: store), .connected(readOnly: false))
        XCTAssertEqual(s.state(in: [Mount(path: "/Volumes/data", type: "nfs", flags: 0, source: "other:/export")],
                               sessions: store), .occupied)
        XCTAssertEqual(s.state(in: [Mount(path: "/Volumes/data", type: "apfs", flags: 0, source: "/dev/disk4s1")],
                               sessions: store), .occupied)
    }

    func testSMBMatchesHostShareUserAndPort() {
        var s = share(.smb, host: "NAS", remote: "/Docs", local: "/Volumes/Docs")
        let store = sessions()
        func state(_ source: String) -> NetworkShareState {
            s.state(in: [Mount(path: "/Volumes/Docs", type: "smbfs", flags: 0, source: source)], sessions: store)
        }
        XCTAssertEqual(state("//nas/Docs"), .connected(readOnly: false))
        XCTAssertEqual(state("//guest@nas/docs"), .connected(readOnly: false))
        XCTAssertEqual(state("//nas:445/Docs"), .connected(readOnly: false))
        XCTAssertEqual(state("//nas:1445/Docs"), .occupied)
        XCTAssertEqual(state("//other/Docs"), .occupied)
        XCTAssertEqual(state("//nas/Other"), .occupied)
        s.user = "me"
        XCTAssertEqual(state("//ME@nas/Docs"), .connected(readOnly: false))
        XCTAssertEqual(state("//you@nas/Docs"), .occupied)
    }

    func testFSKitMountsMatchOnlyThroughTheirSessionReceipt() throws {
        var s = share(.sshfs, local: "/Volumes/box")
        s.usesFSKit = true
        let store = sessions()
        let mount = Mount(path: "/Volumes/box", type: "macfuse", flags: 0, source: "macfuse://\(UUID().uuidString)")
        XCTAssertTrue(NetworkSessionStore.isFSKitVolume(mount))
        XCTAssertEqual(s.state(in: [mount], sessions: store), .occupied, "No receipt: someone else's mount")
        try store.record(s, mount: mount)
        XCTAssertEqual(s.state(in: [mount], sessions: store), .connected(readOnly: false))
        let other = Mount(path: "/Volumes/box", type: "macfuse", flags: 0, source: "macfuse://\(UUID().uuidString)")
        XCTAssertEqual(s.state(in: [other], sessions: store), .occupied, "A later session on the same folder")
        store.forget(s)
        XCTAssertEqual(s.state(in: [mount], sessions: store), .occupied)

        let kext = Mount(path: "/Volumes/box", type: "macfuse", flags: 0, source: "server:/export")
        XCTAssertEqual(s.state(in: [kext], sessions: store), .connected(readOnly: false))
    }

    // MARK: SSHFS command

    func testSSHFSArgumentsKeepReadOnlyOnTheServer() {
        var s = share(.sshfs, local: "/Volumes/box")
        s.user = "me"
        var arguments = SSHFSCommand.arguments(for: s, label: nil)
        XCTAssertEqual(arguments.suffix(2), ["me@server:/export", "/Volumes/box"])
        XCTAssertTrue(arguments.contains("ro"))
        XCTAssertTrue(arguments.contains("sftp_server=" + SSHFSCommand.readOnlyServer))
        XCTAssertFalse(SSHFSCommand.readOnlyServer.contains(","), "FUSE splits option values on commas")
        XCTAssertTrue(arguments.contains("StrictHostKeyChecking=yes"))
        XCTAssertTrue(arguments.contains("BatchMode=yes"))
        XCTAssertFalse(arguments.contains("-f"))

        s.readOnly = false
        s.usesFSKit = true
        s.port = 2222
        s.sshKey = "~/.ssh/id"
        s.localPath = "/private/var/mnt/box"
        arguments = SSHFSCommand.arguments(for: s, label: "Explorer-1")
        XCTAssertTrue(arguments.contains("rw"))
        XCTAssertFalse(arguments.contains { $0.hasPrefix("sftp_server=") })
        XCTAssertEqual(arguments.firstIndex(of: "-p").map { arguments[$0 + 1] }, "2222")
        XCTAssertTrue(arguments.contains("volname=Explorer-1"))
        XCTAssertTrue(arguments.contains("-f"))
        XCTAssertTrue(arguments.contains("nobrowse"))
        XCTAssertTrue(arguments.contains("IdentityFile=" + NSHomeDirectory() + "/.ssh/id"))
    }

    func testNFSOptionsUseVersion4AndGiveUpOnDeadServers() {
        var s = share(local: "/Volumes/data")
        XCTAssertEqual(NFSCommand.options(for: s), "vers=4,tcp,ro,nosuid,nodev,deadtimeout=45")
        s.readOnly = false
        s.port = 2049
        s.localPath = "/private/var/mnt/data"
        XCTAssertEqual(NFSCommand.options(for: s), "vers=4,tcp,rw,nosuid,nodev,deadtimeout=45,port=2049,nobrowse")
    }

    func testRequestsAndRepliesRoundTrip() throws {
        let request = NetworkMountRequest(operation: .unmount, share: share(), interactive: false, sessionsDirectory: "/s")
        XCTAssertEqual(try JSONDecoder().decode(NetworkMountRequest.self, from: JSONEncoder().encode(request)), request)
        let reply = NetworkMountReply(failure: .timedOut, detail: String(repeating: "x", count: 5000))
        XCTAssertEqual(reply.detail?.count, 2000)
        XCTAssertEqual(NetworkMountFailure.timedOut.text(detail: " \n"), NetworkMountFailure.timedOut.message)
        XCTAssertEqual(NetworkMountFailure.timedOut.text(detail: "e"), NetworkMountFailure.timedOut.message + "\ne")
    }

    // MARK: Helper process

    /// The helper built next to the test bundle. These cases never reach a server.
    func runWorker(_ input: Data) throws -> NetworkMountReply {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let worker = products.appendingPathComponent("ExplorerMountWorker")
        try XCTSkipUnless(manager.isExecutableFile(atPath: worker.path), "ExplorerMountWorker not built")
        let process = Process()
        process.executableURL = worker
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: input)
        try stdin.fileHandleForWriting.close()
        let output = try stdout.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        let reply = try JSONDecoder().decode(NetworkMountReply.self, from: output)
        XCTAssertEqual(process.terminationStatus, reply.failure == nil ? 0 : 1)
        return reply
    }

    func request(_ operation: NetworkMountRequest.Operation, _ share: NetworkShare) throws -> Data {
        try JSONEncoder().encode(NetworkMountRequest(operation: operation, share: share, interactive: false,
                                                     sessionsDirectory: root.appendingPathComponent("sessions").path))
    }

    func testWorkerRefusesBadRequestsAndFoldersInUse() throws {
        XCTAssertEqual(try runWorker(Data("junk".utf8)).failure, .helperFailed)

        var invalid = share()
        invalid.host = "bad host"
        let reply = try runWorker(request(.mount, invalid))
        XCTAssertEqual(reply.failure, .invalid)
        XCTAssertEqual(reply.detail, NetworkShareIssue.invalidHost.message)

        // A folder with files: mounting would hide them.
        try file("mnt/keep.txt")
        XCTAssertEqual(try runWorker(request(.mount, share())).failure, .notEmpty)
        XCTAssertTrue(exists(root.appendingPathComponent("mnt/keep.txt")))

        // Something else is mounted there: neither mounted over nor unmounted.
        let dev = share(local: "/dev")
        XCTAssertEqual(try runWorker(request(.mount, dev)).failure, .occupied)
        XCTAssertEqual(try runWorker(request(.unmount, dev)).failure, .occupied)
        XCTAssertTrue(VolumeLister.mounts().contains { $0.path == "/dev" })

        // Disconnecting a location that isn't connected is done already.
        XCTAssertNil(try runWorker(request(.unmount, share(local: root.appendingPathComponent("empty").path))).failure)
    }

    func testAnEmptySSHFSPathMeansTheHomeFolder() {
        let home = NetworkShare(name: "Home", kind: .sshfs, host: "server", remotePath: "")
        XCTAssertNil(home.validate())
        XCTAssertEqual(home.source, "server:")
        for kind in [NetworkShare.Kind.nfs, .smb] {
            XCTAssertEqual(NetworkShare(name: "Home", kind: kind, host: "server", remotePath: "").validate(), .invalidRemotePath)
        }
    }
}
