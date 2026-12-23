import Foundation
import XCTest
@testable import CartridgeBayCore

final class SaveSyncServiceTests: XCTestCase {
    func testBackupEnableAndDisableCloudSymlinkPreservesData() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-saves-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("Home", isDirectory: true)
        let cloudRoot = root.appendingPathComponent("iCloudSaves", isDirectory: true)
        let backupRoot = root.appendingPathComponent("Backups", isDirectory: true)

        let location = EmulatorSaveLocation(
            id: "retroarch-saves",
            emulatorName: "RetroArch",
            categoryTitle: "Saves",
            relativePathFromHome: "Library/Application Support/RetroArch/saves",
            cloudSubpath: "RetroArch/saves"
        )

        let localSaves = fakeHome.appendingPathComponent(location.relativePathFromHome, isDirectory: true)
        try fm.createDirectory(at: localSaves, withIntermediateDirectories: true)
        let sampleSave = localSaves.appendingPathComponent("Starlight.srm")
        let saveBytes = Data("save-data-v1".utf8)
        try saveBytes.write(to: sampleSave)

        let service = SaveSyncService(homeDirectory: fakeHome, fileManager: fm)

        // 1. Inspect localOnly
        let before = service.inspect(location: location, cloudRoot: cloudRoot)
        guard case .localOnly(let fileCount, let totalBytes) = before.state else {
            return XCTFail("Expected localOnly, got \(before.state)")
        }
        XCTAssertEqual(fileCount, 1)
        XCTAssertEqual(totalBytes, Int64(saveBytes.count))

        // 2. Snapshot backup
        let snapshotURL = try service.backupSnapshot(locations: [location], destinationRoot: backupRoot)
        let backedUpFile = snapshotURL.appendingPathComponent("RetroArch/saves/Starlight.srm")
        XCTAssertTrue(fm.fileExists(atPath: backedUpFile.path))

        // 3. Enable cloud symlink
        try service.enableCloudSymlink(for: location, cloudRoot: cloudRoot)
        let linked = service.inspect(location: location, cloudRoot: cloudRoot)
        guard case .linkedToCloud(let target, let linkedCount, _) = linked.state else {
            return XCTFail("Expected linkedToCloud, got \(linked.state)")
        }
        XCTAssertEqual(target.standardizedFileURL.path, cloudRoot.appendingPathComponent("RetroArch/saves").standardizedFileURL.path)
        XCTAssertEqual(linkedCount, 1)
        XCTAssertEqual(try Data(contentsOf: localSaves.appendingPathComponent("Starlight.srm")), saveBytes)

        // 4. Disable cloud symlink restores a real local directory with intact data
        try service.disableCloudSymlink(for: location)
        let unlinked = service.inspect(location: location, cloudRoot: cloudRoot)
        guard case .localOnly(let restoredCount, _) = unlinked.state else {
            return XCTFail("Expected localOnly after disable, got \(unlinked.state)")
        }
        XCTAssertEqual(restoredCount, 1)
        XCTAssertEqual(try Data(contentsOf: localSaves.appendingPathComponent("Starlight.srm")), saveBytes)
    }

    func testInspectMissingLocalReturnsMissingState() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-saves-missing-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let service = SaveSyncService(homeDirectory: root, fileManager: fm)
        let status = service.inspect(
            location: EmulatorSaveCatalog.all[0],
            cloudRoot: root.appendingPathComponent("Cloud")
        )
        XCTAssertEqual(status.state, .missingLocal)
    }

    func testSaveCatalogContainsTwelveUniqueLocations() {
        let all = EmulatorSaveCatalog.all
        XCTAssertEqual(all.count, 12)
        XCTAssertEqual(Set(all.map(\.id)).count, 12)
        for location in all {
            XCTAssertFalse(location.relativePathFromHome.isEmpty)
            XCTAssertFalse(location.cloudSubpath.isEmpty)
        }
    }
}
