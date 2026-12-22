import Foundation
import XCTest
@testable import RetroMacCore

final class ROMScannerTests: XCTestCase {
    func testScansSubfoldersMergesMetadataAndResolvesMediaPriority() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("retromac-scan-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let romsRoot = root.appendingPathComponent("ROMs", isDirectory: true)
        let snesROMDir = romsRoot.appendingPathComponent("snes", isDirectory: true)
        let subROMDir = snesROMDir.appendingPathComponent("Homebrew", isDirectory: true)
        let esdeData = root.appendingPathComponent("ES-DE", isDirectory: true)
        let mediaDir = esdeData.appendingPathComponent("downloaded_media", isDirectory: true)
        let gamelistDir = esdeData.appendingPathComponent("gamelists/snes", isDirectory: true)

        try fm.createDirectory(at: subROMDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: gamelistDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: mediaDir.appendingPathComponent("snes/covers"), withIntermediateDirectories: true)
        try fm.createDirectory(at: mediaDir.appendingPathComponent("snes/3dboxes"), withIntermediateDirectories: true)
        try fm.createDirectory(at: mediaDir.appendingPathComponent("snes/screenshots/Homebrew"), withIntermediateDirectories: true)

        // ROM files
        try Data("rom".utf8).write(to: snesROMDir.appendingPathComponent("Starlight Drift.sfc"))
        try Data("rom".utf8).write(to: subROMDir.appendingPathComponent("Pocket Quest.sfc"))
        try Data("ignored".utf8).write(to: snesROMDir.appendingPathComponent("readme.txt"))

        // Artwork: Starlight has both cover and 3dbox (cover wins); Pocket Quest has only screenshot
        let expectedCover = mediaDir.appendingPathComponent("snes/covers/Starlight Drift.png")
        try Data("img".utf8).write(to: expectedCover)
        try Data("img".utf8).write(to: mediaDir.appendingPathComponent("snes/3dboxes/Starlight Drift.png"))
        let expectedScreenshot = mediaDir.appendingPathComponent("snes/screenshots/Homebrew/Pocket Quest.jpg")
        try Data("img".utf8).write(to: expectedScreenshot)

        let gamelistXML = """
        <?xml version="1.0"?>
        <gameList>
          <game>
            <path>./Starlight Drift.sfc</path>
            <name>星光漂移</name>
            <favorite>true</favorite>
            <playcount>7</playcount>
          </game>
        </gameList>
        """
        try Data(gamelistXML.utf8).write(to: gamelistDir.appendingPathComponent("gamelist.xml"))

        let paths = ESDEPaths(
            esdeDataDirectory: esdeData,
            romsDirectory: romsRoot,
            mediaDirectory: mediaDir
        )
        let snes = GameSystem(
            name: "snes",
            fullName: "Super Nintendo",
            romDirectory: snesROMDir,
            extensions: [".sfc"],
            commands: []
        )

        let games = ROMScanner.scanLibrary(paths: paths, systems: [snes], fileManager: fm)
        XCTAssertEqual(games.count, 2)

        let starlight = try XCTUnwrap(games.first { $0.relativePath == "Starlight Drift.sfc" })
        XCTAssertEqual(starlight.name, "星光漂移")
        XCTAssertTrue(starlight.isFavorite)
        XCTAssertEqual(starlight.playCount, 7)
        XCTAssertEqual(starlight.media.primaryCoverURL?.path, expectedCover.standardizedFileURL.path)

        let pocket = try XCTUnwrap(games.first { $0.relativePath == "Homebrew/Pocket Quest.sfc" })
        XCTAssertEqual(pocket.name, "Pocket Quest")
        XCTAssertEqual(pocket.media.primaryCoverURL?.path, expectedScreenshot.standardizedFileURL.path)
    }
}
