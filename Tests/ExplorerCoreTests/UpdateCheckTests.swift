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

    func testHomebrewOnlyForAppInApplications() {
        XCTAssertFalse(UpdateCheck.isHomebrewInstall(bundlePath: "/Users/me/Downloads/Explorer.app"))
        XCTAssertFalse(UpdateCheck.isHomebrewInstall(bundlePath: "/Applications/Other.app"))
    }

    func testDueOncePerDay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: nil, now: now))
        XCTAssertFalse(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-UpdateCheck.interval), now: now))
        XCTAssertTrue(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(3600), now: now))
    }
}
