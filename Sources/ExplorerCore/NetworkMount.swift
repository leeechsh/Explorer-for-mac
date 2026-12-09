import Foundation

/// What the app asks the mount helper (ExplorerMountWorker) to do. Sent as JSON on the helper's standard input.
public struct NetworkMountRequest: Codable, Sendable, Equatable {
    public enum Operation: String, Codable, Sendable { case mount, unmount }

    public var operation: Operation
    public var share: NetworkShare
    /// A mount the user started may show the system's sign-in window. Automatic ones never do.
    public var interactive: Bool
    /// Where FSKit session receipts live, so tests can use their own folder.
    public var sessionsDirectory: String

    public init(operation: Operation, share: NetworkShare, interactive: Bool,
                sessionsDirectory: String = NetworkShareStore.defaultSessions.directory.path) {
        self.operation = operation; self.share = share; self.interactive = interactive
        self.sessionsDirectory = sessionsDirectory
    }
}

/// The helper's answer, written as JSON on its standard output. No failure means it worked.
public struct NetworkMountReply: Codable, Sendable, Equatable {
    public var failure: NetworkMountFailure?
    /// The system's or the tool's own words, shown under the message.
    public var detail: String?

    public init(failure: NetworkMountFailure? = nil, detail: String? = nil) {
        self.failure = failure
        self.detail = detail.map { String($0.prefix(2000)) }
    }
}

public enum NetworkMountFailure: String, Codable, Sendable, Equatable {
    case invalid, occupied, notEmpty, modeMismatch, timedOut, connectFailed, sshfsMissing,
         fskitDidNotMount, unexpectedVolume, folderFailed, disconnectFailed, helperFailed, emptyOverVersion3

    public var message: String {
        switch self {
        case .invalid: return CL("The network location’s settings aren’t valid.")
        case .occupied: return CL("Another volume is already mounted on this folder.")
        case .notEmpty: return CL("The folder for this location isn’t empty.")
        case .modeMismatch: return CL("The location is connected with a different read/write setting. Disconnect it first.")
        case .timedOut: return CL("The server didn’t respond in time.")
        case .connectFailed: return CL("Couldn’t connect to the server.")
        case .sshfsMissing: return CL("SSHFS isn’t installed. Install macFUSE and SSHFS to use SSH locations.")
        case .fskitDidNotMount: return CL("The SSHFS volume didn’t appear. Check that macFUSE is turned on in System Settings.")
        case .unexpectedVolume: return CL("A different volume was mounted than expected.")
        case .folderFailed: return CL("Couldn’t create the folder for this location.")
        case .disconnectFailed: return CL("Couldn’t disconnect. Files on the location may be in use.")
        case .helperFailed: return CL("The mount helper couldn’t run.")
        case .emptyOverVersion3:
            return CL("The server refused NFS version 4, and over version 3 the shared folder looks empty. The server may need to let this Mac’s user open the folders above it.")
        }
    }

    /// The message, with the system's own words on the next line when there are any.
    public func text(detail: String?) -> String {
        guard let detail = detail?.trimmingCharacters(in: .whitespacesAndNewlines), !detail.isEmpty else { return message }
        return message + "\n" + detail
    }
}

/// How NFS is mounted with mount_nfs.
public enum NFSCommand {
    /// Version 4 over TCP with normal (non-reserved) ports, since Explorer has no admin rights.
    /// No setuid or devices. deadtimeout gives up on a server silent for 45 seconds, as NetFS mounts do,
    /// so a server that goes away can't hang every program that touches the folder forever.
    public static func options(for share: NetworkShare) -> String {
        var options = ["vers=4", "tcp", share.readOnly ? "ro" : "rw", "nosuid", "nodev", "deadtimeout=45"]
        if let port = share.port { options.append("port=\(port)") }
        if !share.isBrowsable { options.append("nobrowse") }
        return options.joined(separator: ",")
    }
}

/// How SSHFS is started.
public enum SSHFSCommand {
    /// Homebrew's install locations on Apple Silicon and Intel.
    public static let candidates = ["/opt/homebrew/bin/sshfs", "/usr/local/bin/sshfs"]

    /// Starts the server's SFTP program in read-only mode (-R), trying the usual install paths.
    /// macFUSE's FSKit back end ignores the "ro" mount option and the kernel shows no read-only flag for it,
    /// so read-only must be enforced by the server. Exits 127 if none is found, so the mount fails instead of
    /// silently allowing writes. No commas: FUSE splits option values on them.
    public static let readOnlyServer = "for s in /usr/lib/openssh/sftp-server /usr/libexec/openssh/sftp-server "
        + "/usr/lib/sftp-server /usr/libexec/sftp-server; do test -x $s && exec $s -R; done; exit 127"

    /// Read-only unless asked, no setuid or devices, never asks for a password or an unknown host key,
    /// and gives up on a silent server instead of waiting forever.
    /// With FSKit, sshfs stays in the foreground (it serves the volume until unmounted) and names the volume `label`,
    /// so the helper can tell its own mount from another one.
    public static func arguments(for share: NetworkShare, label: String?) -> [String] {
        var arguments = ["-o", share.readOnly ? "ro" : "rw", "-o", "nosuid,nodev",
                         "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "ServerAliveInterval=15",
                         "-o", "ServerAliveCountMax=3", "-o", "StrictHostKeyChecking=yes"]
        if share.readOnly { arguments += ["-o", "sftp_server=" + readOnlyServer] }
        if let port = share.port { arguments += ["-p", String(port)] }
        if let label { arguments += ["-f", "-o", "backend=fskit,noalerts", "-o", "volname=" + label] }
        if !share.isBrowsable { arguments += ["-o", "nobrowse"] }
        if share.followSymlinks { arguments += ["-o", "follow_symlinks"] }
        if let key = share.sshKey, !key.isEmpty {
            arguments += ["-o", "IdentitiesOnly=yes", "-o", "IdentityFile=" + NetworkShare.expand(key)]
        }
        return arguments + [share.source, share.mountPoint]
    }
}
