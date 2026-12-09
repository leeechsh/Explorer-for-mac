// Mount helper for network locations. Explorer starts one per operation: it reads a NetworkMountRequest
// as JSON on standard input, mounts or unmounts, writes a NetworkMountReply as JSON on standard output and exits.
// Running this apart from the app keeps slow or stuck mounts, and the sshfs process FSKit keeps alive,
// out of Explorer itself. It runs with the user's own rights and never asks for admin rights.
import Darwin
import ExplorerCore
import Foundation
import NetFS

struct Failure: Error {
    let kind: NetworkMountFailure
    var detail: String?
    init(_ kind: NetworkMountFailure, _ detail: String? = nil) { self.kind = kind; self.detail = detail }
}

func currentMount(at path: String) -> VolumeLister.MountEntry? {
    VolumeLister.mounts().last { $0.path == path }
}

/// Runs a tool and waits up to `timeout` seconds. Output goes to an unlinked temporary file rather than a pipe,
/// so a tool that leaves a daemon holding its output can't keep us waiting. Returns nil status on timeout.
func run(_ tool: String, _ arguments: [String], timeout: TimeInterval) -> (status: Int32?, output: String) {
    guard let log = temporaryLog() else { return (1, "") }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = log
    process.standardError = log
    do { try process.run() } catch { return (1, error.localizedDescription) }
    let deadline = Date().addingTimeInterval(timeout)
    while process.isRunning && Date() < deadline { usleep(100_000) }
    if process.isRunning {
        stop(process)
        return (nil, read(log))
    }
    return (process.terminationStatus, read(log))
}

func temporaryLog() -> FileHandle? {
    var template = Array((NSTemporaryDirectory() + "explorer-mount.XXXXXX").utf8CString)
    let fd = mkstemp(&template)
    guard fd >= 0 else { return nil }
    unlink(&template)
    return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
}

func read(_ log: FileHandle) -> String {
    try? log.seek(toOffset: 0)
    let data = (try? log.read(upToCount: 8192)) ?? Data()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

func stop(_ process: Process) {
    process.terminate()
    for _ in 0..<10 where process.isRunning { usleep(100_000) }
    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
}

// MARK: - Folder

/// Creates the folder if needed and checks it is an empty real folder. Mounting over files would hide them.
func prepareFolder(_ path: String) throws {
    var info = stat()
    if lstat(path, &info) != 0 {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw Failure(.folderFailed, error.localizedDescription)
        }
    } else if info.st_mode & S_IFMT != S_IFDIR {
        throw Failure(.folderFailed, path)
    }
    let names: [String]
    do { names = try FileManager.default.contentsOfDirectory(atPath: path) } catch {
        throw Failure(.folderFailed, error.localizedDescription)
    }
    // Finder may leave its view settings in a folder it showed; mounting over that loses nothing.
    if names.contains(where: { $0 != ".DS_Store" }) { throw Failure(.notEmpty, path) }
}

// MARK: - SMB and NFS

func mountWithNetFS(_ share: NetworkShare, interactive: Bool) throws {
    var components = URLComponents()
    components.scheme = share.kind == .smb ? "smb" : "nfs"
    components.host = share.host
    components.port = share.port
    components.path = share.remotePath
    guard let url = components.url else { throw Failure(.invalid) }

    let open = NSMutableDictionary()
    open[kNAUIOptionKey as String] = interactive ? kNAUIOptionAllowUI as String : kNAUIOptionNoUI as String
    if ["localhost", "127.0.0.1"].contains(share.host) { open[kNetFSAllowLoopbackKey as String] = true }
    let user = share.user?.isEmpty == false ? share.user : nil
    if share.kind == .smb && user == "guest" { open[kNetFSUseGuestKey as String] = true }

    var flags = MNT_NOSUID | MNT_NODEV
    if share.readOnly { flags |= MNT_RDONLY }
    if !share.isBrowsable { flags |= MNT_DONTBROWSE }
    let options = NSMutableDictionary()
    options[kNetFSMountAtMountDirKey as String] = true
    options[kNetFSMountFlagsKey as String] = Int(flags)

    let done = DispatchSemaphore(value: 0)
    var result: Int32 = 0
    var request: AsyncRequestID?
    let start = NetFSMountURLAsync(
        url as CFURL, share.mountPointURL as CFURL, (share.kind == .smb && user != "guest" ? user : nil) as CFString?, nil,
        open, options, &request, DispatchQueue.global()
    ) { status, _, _ in
        result = status
        done.signal()
    }
    if start != 0 { throw Failure(.connectFailed, describe(start)) }
    // A sign-in window may wait on the user; an automatic mount gets a short limit.
    if done.wait(timeout: .now() + (interactive ? 180 : 30)) == .timedOut {
        if let request { NetFSMountURLCancel(request) }
        throw Failure(.timedOut)
    }
    if result != 0 { throw Failure(.connectFailed, describe(result)) }
}

func describe(_ code: Int32) -> String {
    let domain = code > 0 ? NSPOSIXErrorDomain : NSOSStatusErrorDomain
    return "\(NSError(domain: domain, code: Int(code)).localizedDescription) (\(code))"
}

// MARK: - NFS

/// NFS version 4 first: NetFS picks version 3, and some exports, such as ones the server re-exports from another
/// NFS server, list as empty over version 3. Falls back to NetFS when the server refuses version 4.
/// Never waits on a server that is down: a timeout is reported as is rather than retried with NetFS.
/// A version 3 mount that lists as empty is taken back and reported: with version 4 refused, that is far more
/// likely such an export (version 4 refuses it when this Mac's user can't open a folder above it on the server)
/// than a share that is really empty, and a location that looks connected but shows nothing hides the problem.
func mountNFS(_ share: NetworkShare, interactive: Bool) throws {
    let result = run("/sbin/mount_nfs", ["-o", NFSCommand.options(for: share), share.source, share.mountPoint],
                     timeout: interactive ? 60 : 30)
    if result.status == nil {
        // If the mount landed just as time ran out, take back only this location's own mount.
        if let mount = currentMount(at: share.mountPoint), mount.type == "nfs", mount.source == share.source {
            _ = run("/sbin/umount", [share.mountPoint], timeout: 10)
        }
        throw Failure(.timedOut, result.output)
    }
    if result.status == 0 { return }
    do {
        try mountWithNetFS(share, interactive: interactive)
    } catch var failure as Failure {
        // Show why version 4 failed too, since that is usually the more telling message.
        failure.detail = [result.output, failure.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        throw failure
    }
    if isEmptyFolder(share.mountPoint) {
        if let mount = currentMount(at: share.mountPoint), mount.type == "nfs", mount.source == share.source {
            _ = run("/sbin/umount", [share.mountPoint], timeout: 30)
        }
        throw Failure(.emptyOverVersion3, result.output)
    }
}

/// Whether a folder lists no entries. A listing that fails or takes too long counts as not empty.
func isEmptyFolder(_ path: String) -> Bool {
    let listing = run("/bin/ls", ["-A", path], timeout: 15)
    return listing.status == 0 && listing.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

// MARK: - SSHFS

func sshfsTool() throws -> String {
    var reason: String?
    for tool in SSHFSCommand.candidates where FileManager.default.isExecutableFile(atPath: tool) {
        // A missing FUSE library makes sshfs fail at once, so try it before relying on it.
        let check = run(tool, ["--version"], timeout: 10)
        if check.status == 0 { return tool }
        reason = check.output
    }
    throw Failure(.sshfsMissing, reason)
}

func mountWithSSHFS(_ share: NetworkShare, sessions: NetworkSessionStore) throws {
    let tool = try sshfsTool()
    let label = share.usesFSKit ? "Explorer-" + UUID().uuidString : nil
    guard let log = temporaryLog() else { throw Failure(.helperFailed) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = SSHFSCommand.arguments(for: share, label: label)
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = log
    process.standardError = log
    do { try process.run() } catch { throw Failure(.sshfsMissing, error.localizedDescription) }

    let deadline = Date().addingTimeInterval(45)
    while Date() < deadline {
        if let label, let mount = currentMount(at: share.mountPoint), NetworkSessionStore.isFSKitVolume(mount),
           volumeName(share.mountPoint) == label {
            // sshfs keeps serving the volume after this helper exits, until it is unmounted.
            do { try sessions.record(share, mount: mount) } catch { throw Failure(.helperFailed, error.localizedDescription) }
            return
        }
        if !process.isRunning { break }
        usleep(250_000)
    }
    if process.isRunning {
        stop(process)
        throw Failure(.timedOut, read(log))
    }
    // Without FSKit, sshfs puts itself in the background once mounted and exits 0.
    if process.terminationStatus != 0 { throw Failure(.connectFailed, read(log)) }
    if label != nil { throw Failure(.fskitDidNotMount, read(log)) }
}

func volumeName(_ path: String) -> String? {
    try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeNameKey]).volumeName
}

// MARK: - Operations

func mount(_ share: NetworkShare, interactive: Bool, sessions: NetworkSessionStore) throws {
    let path = share.mountPoint
    if let existing = currentMount(at: path) {
        guard share.matches(existing, sessions: sessions) else { throw Failure(.occupied, existing.source) }
        guard modeMatches(share, existing) else { throw Failure(.modeMismatch) }
        return
    }
    try prepareFolder(path)
    switch share.kind {
    case .sshfs: try mountWithSSHFS(share, sessions: sessions)
    case .nfs: try mountNFS(share, interactive: interactive)
    case .smb: try mountWithNetFS(share, interactive: interactive)
    }
    guard let mounted = currentMount(at: path), share.matches(mounted, sessions: sessions) else {
        throw Failure(.unexpectedVolume, currentMount(at: path)?.source)
    }
    if !modeMatches(share, mounted) {
        _ = try? unmount(share, sessions: sessions)
        throw Failure(.modeMismatch)
    }
}

/// Whether the mount's read/write mode is the location's. FSKit volumes never show the kernel's read-only flag,
/// so their mode can't be checked here; their read-only mode is enforced by the server (SSHFSCommand.readOnlyServer).
func modeMatches(_ share: NetworkShare, _ mount: VolumeLister.MountEntry) -> Bool {
    NetworkSessionStore.isFSKitVolume(mount) || mount.isReadOnly == share.readOnly
}

/// Unmounts only this location's own mount, through Disk Arbitration so files in use are never forced closed.
func unmount(_ share: NetworkShare, sessions: NetworkSessionStore) throws {
    let path = share.mountPoint
    guard let existing = currentMount(at: path) else { sessions.forget(share); return }
    guard share.matches(existing, sessions: sessions) else { throw Failure(.occupied, existing.source) }
    let isFSKit = NetworkSessionStore.isFSKitVolume(existing)
    let result = isFSKit ? run("/sbin/umount", [path], timeout: 60) : run("/usr/sbin/diskutil", ["unmount", path], timeout: 60)
    if result.status == nil { throw Failure(.timedOut, result.output) }
    if currentMount(at: path) != nil { throw Failure(.disconnectFailed, result.output) }
    sessions.forget(share)
}

func reply(_ reply: NetworkMountReply) -> Never {
    let data = (try? JSONEncoder().encode(reply)) ?? Data()
    FileHandle.standardOutput.write(data)
    exit(reply.failure == nil ? 0 : 1)
}

let input = (try? FileHandle.standardInput.read(upToCount: 1 << 20)) ?? Data()
guard let request = try? JSONDecoder().decode(NetworkMountRequest.self, from: input) else {
    reply(NetworkMountReply(failure: .helperFailed, detail: "Unreadable request"))
}
if let issue = request.share.validate() { reply(NetworkMountReply(failure: .invalid, detail: issue.message)) }
let sessions = NetworkSessionStore(directory: URL(fileURLWithPath: request.sessionsDirectory, isDirectory: true))
do {
    switch request.operation {
    case .mount: try mount(request.share, interactive: request.interactive, sessions: sessions)
    case .unmount: try unmount(request.share, sessions: sessions)
    }
    reply(NetworkMountReply())
} catch let failure as Failure {
    reply(NetworkMountReply(failure: failure.kind, detail: failure.detail))
} catch {
    reply(NetworkMountReply(failure: .helperFailed, detail: error.localizedDescription))
}
