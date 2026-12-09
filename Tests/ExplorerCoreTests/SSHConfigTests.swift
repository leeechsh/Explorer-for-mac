import XCTest
@testable import ExplorerCore

final class SSHConfigTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func write(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testListsHostNamesInOrderWithoutPatternsOrRepeats() throws {
        let config = try write("config", """
        # Servers
        Host alpha
            HostName 10.0.0.1
        Host beta short-beta
          HostName beta.example.com
        host=gamma
        HOST "quoted name" alpha
        Host *.internal !blocked ser?er
        Host *
            ServerAliveInterval 30
        Match host delta
            User someone
        Host  epsilon   # trailing comment
        """)
        XCTAssertEqual(SSHConfig.hosts(in: config), ["alpha", "beta", "short-beta", "gamma", "quoted name", "epsilon"])
    }

    func testFollowsIncludeLines() throws {
        let extra = try write("extra.conf", "Host included\n")
        _ = try write("more-1.conf", "Host globbed-one\n")
        _ = try write("more-2.conf", "Host globbed-two\n")
        let config = try write("config", """
        Host first
        Include \(extra.path)
        Include \(folder.path)/more-*.conf
        Host last
        """)
        XCTAssertEqual(SSHConfig.hosts(in: config), ["first", "included", "globbed-one", "globbed-two", "last"])
    }

    func testIncludeLoopsStop() throws {
        let config = folder.appendingPathComponent("config")
        try "Host looped\nInclude \(config.path)\n".write(to: config, atomically: true, encoding: .utf8)
        XCTAssertEqual(SSHConfig.hosts(in: config), ["looped"])
    }

    func testMissingFileGivesNoHosts() {
        XCTAssertEqual(SSHConfig.hosts(in: folder.appendingPathComponent("absent")), [])
    }

    // MARK: Settings for one host

    private let baseline = SSHConfig.parseResolved("""
    user me
    hostname explorer-defaults.invalid
    port 22
    identityfile ~/.ssh/id_rsa
    identityfile ~/.ssh/id_ed25519
    """)

    func testHostSettingsKeepOnlyWhatTheHostSetsItself() {
        let resolved = SSHConfig.parseResolved("""
        user deploy
        hostname 10.0.0.5
        port 2222
        identityfile ~/.ssh/work_key
        """)
        XCTAssertEqual(SSHConfig.settings(resolved: resolved, baseline: baseline), SSHConfig.HostSettings(
            user: "deploy", port: 2222, identityFiles: ["~/.ssh/work_key"],
            ownUser: "deploy", ownPort: 2222, ownKey: "~/.ssh/work_key"))
    }

    func testDefaultsStayAsHints() {
        let resolved = SSHConfig.parseResolved("""
        user me
        hostname server.example
        port 22
        identityfile ~/.ssh/id_rsa
        identityfile ~/.ssh/id_ed25519
        """)
        let settings = SSHConfig.settings(resolved: resolved, baseline: baseline)
        XCTAssertEqual(settings?.user, "me")
        XCTAssertNil(settings?.ownUser)
        XCTAssertNil(settings?.ownPort)
        XCTAssertNil(settings?.ownKey)
    }

    func testSeveralOwnKeysAreNotFilled() {
        let resolved = SSHConfig.parseResolved("user me\nport 22\nidentityfile ~/.ssh/a\nidentityfile ~/.ssh/b\n")
        XCTAssertNil(SSHConfig.settings(resolved: resolved, baseline: baseline)?.ownKey)
    }

    func testNamesThatLookLikeOptionsAreNotResolved() {
        XCTAssertNil(SSHConfig.settings(for: "-oProxyCommand=true"))
    }
}
