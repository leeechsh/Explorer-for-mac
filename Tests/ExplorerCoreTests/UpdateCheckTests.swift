import Foundation
import XCTest
@testable import ExplorerCore

final class UpdateCheckTests: XCTestCase {
    func testVersionComparisonIsNumeric() {
        XCTAssertTrue(UpdateCheck.isNewer("1.2.10", than: "1.2.9"))
        XCTAssertTrue(UpdateCheck.isNewer("v1.3.0", than: "1.2.1"))
        XCTAssertTrue(UpdateCheck.isNewer("2.0", than: "1.9.9"))
        XCTAssertTrue(UpdateCheck.isNewer("1.2.1.1", than: "1.2.1"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2.1", than: "1.2.1"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2", than: "1.2.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.2.0", than: "1.10.0"))
        XCTAssertFalse(UpdateCheck.isNewer("1.3.0-beta", than: "1.3.0"))
        XCTAssertFalse(UpdateCheck.isNewer("v1..3", than: "1.2.1"))
        XCTAssertFalse(UpdateCheck.isNewer("2.", than: "1.2.1"))
        XCTAssertFalse(UpdateCheck.isNewer("latest", than: "1.2.1"))
    }

    func testParsesLatestRelease() throws {
        let json = #"{"tag_name":"v1.3.0","html_url":"https://github.com/leeechsh/Explorer-for-mac/releases/tag/v1.3.0","draft":false,"prerelease":false}"#
        let release = try XCTUnwrap(UpdateCheck.parse(Data(json.utf8)))
        XCTAssertEqual(release.version, "1.3.0")
        XCTAssertEqual(release.pageURL.absoluteString, "https://github.com/leeechsh/Explorer-for-mac/releases/tag/v1.3.0")
    }

    func testIgnoresDraftsPrereleasesAndGarbage() {
        let pre = #"{"tag_name":"v2.0.0","html_url":"https://example.com","prerelease":true}"#
        let draft = #"{"tag_name":"v2.0.0","html_url":"https://example.com","draft":true}"#
        XCTAssertNil(UpdateCheck.parse(Data(pre.utf8)))
        XCTAssertNil(UpdateCheck.parse(Data(draft.utf8)))
        XCTAssertNil(UpdateCheck.parse(Data(#"{"message":"Not Found"}"#.utf8)))
        XCTAssertNil(UpdateCheck.parse(Data("not json".utf8)))
        XCTAssertNil(UpdateCheck.parse(Data(#"{"tag_name":"latest","html_url":"https://example.com"}"#.utf8)))
        for page in ["", "releases/v2", "file:///Applications", "http://github.com/x", "https://evil.example/x"] {
            let json = #"{"tag_name":"v9.0.0","html_url":"\#(page)"}"#
            XCTAssertNil(UpdateCheck.parse(Data(json.utf8)), page)
        }
    }

    func testParsesAssetsAndPicksTheFilesForThisArchitecture() throws {
        let base = "https://github.com/leeechsh/Explorer-for-mac/releases/download/v1.5.0/"
        let json = #"""
        {"tag_name":"v1.5.0","html_url":"https://github.com/leeechsh/Explorer-for-mac/releases/tag/v1.5.0",
         "assets":[{"name":"Explorer-1.5.0-arm64.zip","browser_download_url":"\#(base)Explorer-1.5.0-arm64.zip"},
                   {"name":"Explorer-1.5.0-x86_64.zip","browser_download_url":"\#(base)Explorer-1.5.0-x86_64.zip"},
                   {"name":"SHA256SUMS.txt","browser_download_url":"\#(base)SHA256SUMS.txt"},
                   {"name":"evil.zip","browser_download_url":"https://evil.example/evil.zip"},
                   {"name":"plain.zip","browser_download_url":"http://github.com/plain.zip"}]}
        """#
        let release = try XCTUnwrap(UpdateCheck.parse(Data(json.utf8)))
        XCTAssertEqual(Set(release.assets.keys), ["Explorer-1.5.0-arm64.zip", "Explorer-1.5.0-x86_64.zip", "SHA256SUMS.txt"])
        let intel = try XCTUnwrap(release.updateFiles(arch: "x86_64"))
        XCTAssertEqual(intel.archive.lastPathComponent, "Explorer-1.5.0-x86_64.zip")
        XCTAssertEqual(intel.checksums.lastPathComponent, "SHA256SUMS.txt")
        XCTAssertNotNil(release.updateFiles())
        XCTAssertNil(release.updateFiles(arch: "ppc"))
        // Releases without a checksum file (older releases) don't update themselves.
        let old = UpdateCheck.Release(version: "1.5.0", pageURL: release.pageURL,
                                      assets: ["Explorer-1.5.0-arm64.zip": intel.archive])
        XCTAssertNil(old.updateFiles(arch: "arm64"))
    }

    func testFindsChecksumForAFile() {
        let a = String(repeating: "a", count: 64), b = String(repeating: "B", count: 64)
        let sums = "\(a)  Explorer-1.5.0-arm64.zip\n\(b) *Explorer-1.5.0-x86_64.zip\nnot a line\n1234  short.zip\n"
        XCTAssertEqual(UpdateCheck.checksum(for: "Explorer-1.5.0-arm64.zip", in: sums), a)
        XCTAssertEqual(UpdateCheck.checksum(for: "Explorer-1.5.0-x86_64.zip", in: sums), b.lowercased())
        XCTAssertNil(UpdateCheck.checksum(for: "short.zip", in: sums))
        XCTAssertNil(UpdateCheck.checksum(for: "missing.zip", in: sums))
    }

    func testOnlyReplacesAWritableAppThatIsNotTranslocated() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = dir.appendingPathComponent("Explorer.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(UpdateCheck.canReplaceApp(at: app.path))
        XCTAssertFalse(UpdateCheck.canReplaceApp(at: dir.path))
        XCTAssertFalse(UpdateCheck.canReplaceApp(at: "/private/var/folders/x/AppTranslocation/ABC/d/Explorer.app"))
        XCTAssertFalse(UpdateCheck.canReplaceApp(at: "/System/Applications/Explorer.app"))
    }

    func testDueOncePerDay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-UpdateCheck.interval), now: now))
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }
}
