import Foundation
import XCTest
@testable import CartridgeBayCore

final class GameDeletionServiceTests: XCTestCase {
    private var tempRoot: URL!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CartridgeBayDeleteTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testDeletesCueAndBinCompanionsMediaAndGamelistNode() throws {
        let fm = FileManager.default
        let esdeData = tempRoot.appendingPathComponent("es-de", isDirectory: true)
        let romsRoot = tempRoot.appendingPathComponent("roms", isDirectory: true)
        let psxDir = romsRoot.appendingPathComponent("psx", isDirectory: true)
        let mediaDir = esdeData.appendingPathComponent("downloaded_media/psx/covers", isDirectory: true)
        let gamelistDir = esdeData.appendingPathComponent("gamelists/psx", isDirectory: true)
        try fm.createDirectory(at: psxDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: gamelistDir, withIntermediateDirectories: true)

        let cueURL = psxDir.appendingPathComponent("Ridge.cue")
        let binURL = psxDir.appendingPathComponent("Ridge (Track 1).bin")
        let coverURL = mediaDir.appendingPathComponent("Ridge.png")
        try Data("FILE \"Ridge (Track 1).bin\" BINARY\n".utf8).write(to: cueURL)
        try Data([0x00, 0x01]).write(to: binURL)
        try Data([0x89, 0x50]).write(to: coverURL)

        let gamelistURL = gamelistDir.appendingPathComponent("gamelist.xml")
        let xml = """
        <?xml version="1.0"?>
        <gameList>
          <game>
            <path>./Ridge.cue</path>
            <name>Ridge Racer</name>
          </game>
          <game>
            <path>./KeepMe.chd</path>
            <name>Keep Me</name>
          </game>
        </gameList>
        """
        try Data(xml.utf8).write(to: gamelistURL)

        let paths = ESDEPaths(
            esdeDataDirectory: esdeData,
            romsDirectory: romsRoot,
            mediaDirectory: esdeData.appendingPathComponent("downloaded_media", isDirectory: true)
        )
        let game = GameEntry(
            systemName: "psx",
            romURL: cueURL,
            relativePath: "Ridge.cue",
            name: "Ridge Racer",
            media: GameMedia(coverURL: coverURL)
        )

        var trashed: [URL] = []
        let service = GameDeletionService(fileManager: fm) { url in
            trashed.append(url)
            try fm.removeItem(at: url)
        }

        let outcome = try service.deleteGames([game], paths: paths, includeMedia: true, isWriteLocked: false)
        XCTAssertEqual(outcome.deletedGameIDs, [game.id])
        XCTAssertEqual(outcome.trashedROMFilesCount, 2)
        XCTAssertEqual(outcome.trashedMediaFilesCount, 1)
        XCTAssertTrue(outcome.failures.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: cueURL.path))
        XCTAssertFalse(fm.fileExists(atPath: binURL.path))
        XCTAssertFalse(fm.fileExists(atPath: coverURL.path))

        let remaining = try GamelistStore.readRecords(from: gamelistURL)
        XCTAssertNil(remaining["Ridge.cue"])
        XCTAssertEqual(remaining["KeepMe.chd"]?.name, "Keep Me")
    }

    func testRejectsDeletionWhenWriteLockedByESDE() throws {
        let paths = ESDEPaths(
            esdeDataDirectory: tempRoot.appendingPathComponent("es-de", isDirectory: true),
            romsDirectory: tempRoot.appendingPathComponent("roms", isDirectory: true),
            mediaDirectory: tempRoot.appendingPathComponent("media", isDirectory: true)
        )
        let game = GameEntry(
            systemName: "nes",
            romURL: tempRoot.appendingPathComponent("roms/nes/Mario.nes"),
            relativePath: "Mario.nes",
            name: "Mario"
        )
        let service = GameDeletionService()
        XCTAssertThrowsError(
            try service.deleteGames([game], paths: paths, includeMedia: false, isWriteLocked: true)
        ) { error in
            XCTAssertEqual(error as? GamelistStoreError, GamelistStoreError.writeLockedByESDE)
        }
    }
}
