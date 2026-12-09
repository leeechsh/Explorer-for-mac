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

    func testMountTableRowsSkipHiddenVolumesAndSpotRemoteOnes() {
        let local = UInt32(MNT_LOCAL), hidden = UInt32(MNT_DONTBROWSE)
        XCTAssertTrue(VolumeLister.MountEntry(path: "/", type: "apfs", flags: local | hidden).isListed)
        XCTAssertFalse(VolumeLister.MountEntry(path: "/dev", type: "devfs", flags: local | hidden).isListed)
        XCTAssertTrue(VolumeLister.MountEntry(path: "/Volumes/USB", type: "msdos", flags: local).isListed)

        XCTAssertFalse(VolumeLister.MountEntry(path: "/Volumes/USB", type: "msdos", flags: local).isRemote)
        XCTAssertTrue(VolumeLister.MountEntry(path: "/Volumes/share", type: "nfs", flags: 0).isRemote)
        XCTAssertTrue(VolumeLister.MountEntry(path: "/Volumes/share", type: "smbfs", flags: local).isRemote)
        XCTAssertTrue(VolumeLister.MountEntry(path: "/Users/me/ssh", type: "macfuse", flags: local).isRemote)
    }

    func testNetworkVolumesUseTheMountTableWithoutAskingTheServer() {
        // A path that does not exist: any question to the file system would fail, so the details must come from the row.
        let row = VolumeLister.MountEntry(path: "/Volumes/gone-\(UUID().uuidString)", type: "nfs", flags: 0,
                                          totalBytes: 2_000, availableBytes: 500)
        let volume = VolumeLister.remoteVolume(row)
        XCTAssertEqual(volume.name, URL(fileURLWithPath: row.path).lastPathComponent)
        XCTAssertEqual(volume.kind, .network)
        XCTAssertEqual([volume.totalBytes, volume.availableBytes], [2_000, 500])
        XCTAssertTrue(volume.isEjectable)
    }

    func testLocalPathsAreNotOnRemoteVolumes() {
        XCTAssertFalse(VolumeLister.isOnRemoteVolume(root))
        XCTAssertFalse(VolumeLister.isOnRemoteVolume(URL(fileURLWithPath: "/")))
        for mount in VolumeLister.mounts() where mount.isRemote {
            XCTAssertTrue(VolumeLister.isOnRemoteVolume(URL(fileURLWithPath: mount.path).appendingPathComponent("a/b")))
        }
    }

    func testLiveVolumeListMatchesTheKernelMountTable() {
        let listed = Set(VolumeLister.mounts().filter(\.isListed).map(\.path))
        let volumes = VolumeLister.volumes()
        XCTAssertEqual(volumes.first?.url.path, "/")
        XCTAssertTrue(Set(volumes.map(\.url.path)).subtracting(["/"]).isSubset(of: listed))
        let remote = Set(VolumeLister.mounts().filter { $0.isListed && $0.isRemote }.map(\.path))
        XCTAssertTrue(remote.isSubset(of: Set(volumes.map(\.url.path))))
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
