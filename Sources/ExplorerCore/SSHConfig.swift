import Darwin
import Foundation

/// Host names from the user's SSH client settings, offered when choosing an SSHFS server.
/// Picking one saves the name itself, so ssh still applies the host's settings (address, user, port, key).
public enum SSHConfig {
    /// ~/.ssh/config.
    public static var defaultURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh/config")
    }

    /// The names in Host lines, in file order and without repeats, following Include lines.
    /// Patterns (with *, ? or !) are left out, since they aren't a server to connect to. Match blocks are ignored.
    /// A missing or unreadable file gives no names.
    public static func hosts(in url: URL = defaultURL) -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        collect(url, depth: 0) { name in
            if seen.insert(name).inserted { names.append(name) }
        }
        return names
    }

    /// ssh's own limit on nested Include lines.
    private static let maxDepth = 16

    private static func collect(_ url: URL, depth: Int, _ add: (String) -> Void) {
        guard depth <= maxDepth, let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (keyword, arguments) = parse(line) else { continue }
            switch keyword {
            case "host":
                for name in arguments where !name.contains(where: { "*?!".contains($0) }) { add(name) }
            case "include":
                for pattern in arguments {
                    for file in expand(pattern) { collect(file, depth: depth + 1, add) }
                }
            default:
                break
            }
        }
    }

    /// The lowercased keyword and its arguments. Keywords may be followed by spaces or "=", and arguments may be quoted.
    static func parse<S: StringProtocol>(_ line: S) -> (String, [String])? {
        var words: [String] = []
        var word = ""
        var quoted = false
        var hasWord = false
        for character in line {
            if character == "\"" {
                quoted.toggle()
                hasWord = true
            } else if !quoted && character == "#" && word.isEmpty {
                break
            } else if !quoted && (character == " " || character == "\t" || (character == "=" && words.isEmpty)) {
                if hasWord { words.append(word) }
                word = ""
                hasWord = false
            } else {
                word.append(character)
                hasWord = true
            }
        }
        if hasWord { words.append(word) }
        guard let keyword = words.first else { return nil }
        return (keyword.lowercased(), Array(words.dropFirst()))
    }

    /// Files an Include pattern names. Relative patterns are in ~/.ssh, as ssh reads them for the user's file.
    private static func expand(_ pattern: String) -> [URL] {
        var path = pattern
        if path.hasPrefix("~/") { path = NSHomeDirectory() + path.dropFirst(1) }
        if !path.hasPrefix("/") { path = NSHomeDirectory() + "/.ssh/" + path }
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(path, 0, nil, &result) == 0 else { return [] }
        return (0..<Int(result.gl_pathc)).compactMap { index in
            result.gl_pathv[index].map { URL(fileURLWithPath: String(cString: $0)) }
        }
    }
}

// MARK: - Settings for one host

extension SSHConfig {
    /// What ssh uses to reach a host. `user`, `port` and `identityFiles` are what ssh would use;
    /// the `own` values are only those this host's entries set, rather than ssh's defaults or settings for every host.
    public struct HostSettings: Equatable, Sendable {
        public var user: String
        public var port: Int
        public var identityFiles: [String]
        public var ownUser: String?
        public var ownPort: Int?
        /// Set only when the host names exactly one key of its own.
        public var ownKey: String?
    }

    /// A host name no Host entry should match, for telling a host's own settings from everyone's.
    static let baselineHost = "explorer-defaults.invalid"

    /// The settings ssh would use for `host`, read with `ssh -G`, which applies the config without connecting.
    /// Nil if the name could be taken for an option, or ssh fails or takes too long. Blocks, so call it off the main thread.
    public static func settings(for host: String, ssh: String = "/usr/bin/ssh", timeout: TimeInterval = 3) -> HostSettings? {
        guard host.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]*$"#, options: .regularExpression) != nil,
              let resolved = resolve(host, ssh: ssh, timeout: timeout),
              let baseline = resolve(baselineHost, ssh: ssh, timeout: timeout) else { return nil }
        return settings(resolved: resolved, baseline: baseline)
    }

    static func settings(resolved: [String: [String]], baseline: [String: [String]]) -> HostSettings? {
        guard let user = resolved["user"]?.first, let port = resolved["port"]?.first.flatMap({ Int($0) }) else { return nil }
        let keys = resolved["identityfile"] ?? []
        let ownKeys = keys == (baseline["identityfile"] ?? []) ? [] : keys
        return HostSettings(
            user: user, port: port, identityFiles: keys,
            ownUser: user == baseline["user"]?.first ? nil : user,
            ownPort: String(port) == baseline["port"]?.first ? nil : port,
            ownKey: ownKeys.count == 1 ? ownKeys[0] : nil)
    }

    /// Runs `ssh -G host` and reads its "keyword value" lines. Keywords that repeat, such as identityfile, keep every value.
    static func resolve(_ host: String, ssh: String, timeout: TimeInterval) -> [String: [String]]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ssh)
        process.arguments = ["-G", host]
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        timer.cancel()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
        return parseResolved(String(decoding: data, as: UTF8.self))
    }

    static func parseResolved(_ text: String) -> [String: [String]] {
        var values: [String: [String]] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            values[parts[0].lowercased(), default: []].append(String(parts[1]))
        }
        return values
    }
}
