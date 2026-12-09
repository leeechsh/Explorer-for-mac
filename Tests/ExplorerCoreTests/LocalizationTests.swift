import Foundation
import XCTest
@testable import ExplorerCore

final class LocalizationTests: XCTestCase {
    func testErrorsKeepEnglishFallbackAndLiteralFormatCharacters() {
        let path = "/tmp/100% %@ document.txt"
        let cases: [(FileOperationError, String)] = [
            (.invalidName(path), "The name is invalid: \(path)"),
            (.alreadyExists(path), "An item with the same name already exists: \(path)"),
            (.destinationInsideSource(path), "The destination folder is inside the source folder: \(path)"),
            (.destinationContainsSource(path), "The destination item contains the source: \(path)"),
            (.notFound(path), "Item not found: \(path)"),
            (.cancelled, "The file operation was canceled."),
        ]
        for (error, expected) in cases {
            XCTAssertEqual(error.localizedDescription, expected)
        }
    }

    func testPartialDeletionKeepsAllPathsAndFailureReason() {
        let deleted = [URL(fileURLWithPath: "/tmp/first.txt"), URL(fileURLWithPath: "/tmp/100%.txt")]
        let failed = URL(fileURLWithPath: "/tmp/failed.txt")
        let error = FileOperationError.partialDeletion(deleted: deleted, failed: failed, reason: "denied %@")
        XCTAssertEqual(error.localizedDescription,
                       "Permanent deletion failed: /tmp/failed.txt\ndenied %@\nDeleted:\n/tmp/first.txt\n/tmp/100%.txt")
    }
}
