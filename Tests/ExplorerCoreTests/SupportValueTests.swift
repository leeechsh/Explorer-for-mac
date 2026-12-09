import Foundation
import XCTest
@testable import ExplorerCore

final class SupportValueTests: XCTestCase {
    func testHumanSizeUsesBinaryUnitsAndThreeSignificantDigits() {
        for (bytes, expected) in [(Int64(0), "0 B"), (-100, "0 B"), (512, "512 B"), (1023, "1023 B"),
                                  (1024, "1 KB"), (1536, "1.5 KB"), (12_697, "12.3 KB"), (126_464, "123 KB"),
                                  (1_572_864, "1.5 MB"), (3_435_973_837, "3.2 GB"), (Int64.max, "8 EB")] {
            XCTAssertEqual(SizeFormatter.humanSize(bytes), expected, "\(bytes)")
        }
    }

    func testHumanSizeNeverShowsFourDigitsAboveBytesAndTruncates() {
        // From 1000 KB on, step up to MB.
        XCTAssertEqual(SizeFormatter.humanSize(1000 * 1024), "0.97 MB")
        XCTAssertEqual(SizeFormatter.humanSize(999 * 1024), "999 KB")
        // Values that would round to "1000 KB" stop at 999.
        XCTAssertEqual(SizeFormatter.humanSize(999 * 1024 + 1023), "999 KB")
        XCTAssertEqual(SizeFormatter.humanSize(2047), "1.99 KB")
        XCTAssertEqual(SizeFormatter.humanSize(1_073_741_823), "0.99 GB")
    }

    func testSizesUseLocaleSeparators() {
        let spanish = Locale(identifier: "es")
        XCTAssertEqual(SizeFormatter.humanSize(1536, locale: spanish), "1,5 KB")
        XCTAssertEqual(SizeFormatter.humanSize(1023, locale: spanish), "1023 B")
        XCTAssertEqual(SizeFormatter.humanSize(12_697 * 1024, locale: spanish), "12,3 MB")
        XCTAssertEqual(SizeFormatter.humanSize(1536, locale: Locale(identifier: "ja")), "1.5 KB")
    }

    func testWildcardWithoutGlobUsesCaseInsensitiveSubstring() {
        XCTAssertTrue(WildcardMatcher.matches("Report.TXT", pattern: "PORT"))
        XCTAssertTrue(WildcardMatcher.matches("보고서.txt", pattern: "보고"))
        XCTAssertTrue(WildcardMatcher.matches("anything", pattern: ""))
        XCTAssertFalse(WildcardMatcher.matches("report.txt", pattern: "pdf"))
    }

    func testWildcardStarsAndQuestionMarksMatchWholeName() {
        let examples: [(String, String, Bool)] = [
            ("Report.TXT", "*.txt", true), ("a.txt", "?.txt", true), ("ab.txt", "?.txt", false),
            ("prefix-report.txt", "report*", false), ("ababa", "*aba", true),
            ("abcXYZdef", "a*c*d*f", true), ("abc", "a*d", false), ("", "*", true),
            ("", "?", false), ("abc", "**a**?**c**", true), ("a+b.txt", "a+b.*", true),
            ("😀.txt", "?.txt", true), ("abc", "*?*?*?*?", false)
        ]
        for (name, pattern, expected) in examples {
            XCTAssertEqual(WildcardMatcher.matches(name, pattern: pattern), expected, "\(name), \(pattern)")
        }
    }

    func testClipboardCopyCutAndClear() {
        let a = URL(fileURLWithPath: "/tmp/a")
        let b = URL(fileURLWithPath: "/tmp/b")
        var clipboard = FileClipboard()
        XCTAssertEqual(clipboard.urls, [])
        clipboard.set([a, b], mode: .copy)
        XCTAssertFalse(clipboard.isCut(a))
        clipboard.set([a], mode: .cut)
        XCTAssertTrue(clipboard.isCut(a))
        XCTAssertFalse(clipboard.isCut(b))
        clipboard.clear()
        XCTAssertTrue(clipboard.urls.isEmpty)
        XCTAssertEqual(clipboard.mode, .copy)
        XCTAssertFalse(clipboard.isCut(a))
    }
}
