import Foundation
import XCTest
@testable import ExplorerCore

final class LocationsTests: TemporaryDirectoryTestCase {
    func testVolumeKinds() {
        XCTAssertEqual(VolumeKind.classify(isRoot: true, isInternal: false, isLocal: true, format: "apfs"), .internal)
        XCTAssertEqual(VolumeKind.classify(isRoot: false, isInternal: true, isLocal: true, format: "apfs"), .internal)
        XCTAssertEqual(VolumeKind.classify(isRoot: false, isInternal: false, isLocal: true, format: "msdos"), .external)
        XCTAssertEqual(VolumeKind.classify(isRoot: false, isInternal: false, isLocal: true, format: "cd9660"), .optical)
        XCTAssertEqual(VolumeKind.classify(isRoot: false, isInternal: false, isLocal: true, format: "SMBFS"), .network)
        XCTAssertEqual(VolumeKind.classify(isRoot: false, isInternal: false, isLocal: false, format: nil), .network)
    }

    func testVolumesSortStartupFirstThenByKindAndName() {
        func volume(_ path: String, _ name: String, _ kind: VolumeKind) -> VolumeInfo {
            VolumeInfo(url: URL(fileURLWithPath: path), name: name, totalBytes: 0, availableBytes: 0,
                       isRemovable: false, isInternal: kind == .internal, kind: kind)
        }
        let volumes = [volume("/Volumes/share", "Share", .network), volume("/Volumes/b", "b", .external),
                       volume("/Volumes/A", "A", .external), volume("/", "Macintosh HD", .internal)]
        XCTAssertEqual(volumes.sorted(by: VolumeLister.order).map(\.name), ["Macintosh HD", "A", "b", "Share"])
        XCTAssertEqual(VolumeLister.volumes().first?.url.path, "/")
    }

    func testCloudDrivesListICloudFirstAndNameAccountsOnlyWhenNeeded() throws {
        try folder("Library/Mobile Documents/com~apple~CloudDocs")
        try folder("Library/CloudStorage/OneDrive-Personal")
        try folder("Library/CloudStorage/GoogleDrive-a@example.com")
        try folder("Library/CloudStorage/GoogleDrive-b@example.com")
        try folder("Library/CloudStorage/Dropbox")
        try file("Library/CloudStorage/notes.txt")
        let drives = CloudDriveLister.drives(home: root)
        XCTAssertEqual(drives.map(\.name), ["iCloud Drive", "Dropbox", "Google Drive (a@example.com)",
                                            "Google Drive (b@example.com)", "OneDrive"])
        XCTAssertEqual(drives.map(\.isICloud), [true, false, false, false, false])
        XCTAssertEqual(drives.last?.url.lastPathComponent, "OneDrive-Personal")
    }

    func testNoCloudDrivesWhenFoldersAreMissing() {
        XCTAssertTrue(CloudDriveLister.drives(home: root).isEmpty)
    }
}

final class FileAccessTests: XCTestCase {
    func testPermissionErrorsAreRecognised() {
        XCTAssertTrue(FileAccess.isPermissionDenied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoPermissionError)))
        XCTAssertTrue(FileAccess.isPermissionDenied(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))])
        XCTAssertTrue(FileAccess.isPermissionDenied(wrapped))
        XCTAssertFalse(FileAccess.isPermissionDenied(NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)))
    }

    func testTrashListingWithoutFullDiskAccessIsPermissionDenied() throws {
        guard let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first else { return }
        do {
            _ = try DirectoryLister.contents(of: trash, showHidden: false)
        } catch {
            // Without Full Disk Access the listing fails; it must be classed as a permission problem.
            XCTAssertTrue(FileAccess.isPermissionDenied(error), "\(error)")
        }
    }
}

final class FileItemURLTests: TemporaryDirectoryTestCase {
    func testLoadedURLIsEqualToTheRequestedOne() throws {
        for url in [try file("plain.txt"), try file("한글 이름 #1.txt"), try folder("sub folder"),
                    root.appendingPathComponent("sub folder", isDirectory: true)] {
            let item = try FileItem.load(url)
            XCTAssertEqual(item.url, url.standardizedFileURL)
            XCTAssertEqual(item.url.hashValue, url.standardizedFileURL.hashValue)
        }
    }
}
