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
