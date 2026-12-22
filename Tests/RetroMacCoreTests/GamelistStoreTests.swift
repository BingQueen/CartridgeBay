import Foundation
import XCTest
@testable import RetroMacCore

final class GamelistStoreTests: XCTestCase {
    private func makeTempGamelistURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("retromac-gamelist-\(UUID().uuidString)", isDirectory: true)
        return dir.appendingPathComponent("gamelist.xml")
    }

    func testLosslessUpdatePreservesUnknownTagsAndFolders() throws {
        let url = makeTempGamelistURL()
        let parent = url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let originalXML = """
        <?xml version="1.0"?>
        <gameList>
          <alternativeEmulator>
            <label>Custom Core</label>
          </alternativeEmulator>
          <folder>
            <path>./FavoritesFolder</path>
            <name>Homebrew Pack</name>
          </folder>
          <game>
            <path>./Starlight Drift.sfc</path>
            <name>Starlight Drift</name>
            <desc>Original description</desc>
            <playcount>3</playcount>
            <controller>snes_pad</controller>
            <customtag>preserve-me</customtag>
          </game>
        </gameList>
        """
        try Data(originalXML.utf8).write(to: url)

        let playedAt = try XCTUnwrap(GamelistDateFormatter.parse("20261222T103000"))
        try GamelistStore.applyUpdate(
            GameMetadataUpdate(
                isFavorite: true,
                playCount: 4,
                lastPlayed: playedAt,
                gameTimeMinutes: 45
            ),
            forNormalizedPath: "Starlight Drift.sfc",
            defaultName: "Starlight Drift",
            in: url,
            isWriteLocked: false
        )

        let writtenText = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(writtenText.contains("<alternativeEmulator>"))
        XCTAssertTrue(writtenText.contains("<folder>"))
        XCTAssertTrue(writtenText.contains("<controller>snes_pad</controller>"))
        XCTAssertTrue(writtenText.contains("<customtag>preserve-me</customtag>"))
        XCTAssertTrue(writtenText.contains("<desc>Original description</desc>"))

        let records = try GamelistStore.readRecords(from: url)
        let record = try XCTUnwrap(records["Starlight Drift.sfc"])
        XCTAssertTrue(record.isFavorite)
        XCTAssertEqual(record.playCount, 4)
        XCTAssertEqual(record.gameTimeMinutes, 45)
        XCTAssertEqual(record.lastPlayed, playedAt)
    }

    func testCreatesNewGamelistWhenMissing() throws {
        let url = makeTempGamelistURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        try GamelistStore.applyUpdate(
            GameMetadataUpdate(isFavorite: true, altEmulator: "Snes9x (Standalone)"),
            forNormalizedPath: "./Sub/Amber Citadel.sfc",
            defaultName: "Amber Citadel",
            in: url,
            isWriteLocked: false
        )

        let records = try GamelistStore.readRecords(from: url)
        let record = try XCTUnwrap(records["Sub/Amber Citadel.sfc"])
        XCTAssertEqual(record.name, "Amber Citadel")
        XCTAssertTrue(record.isFavorite)
        XCTAssertEqual(record.altEmulator, "Snes9x (Standalone)")
    }

    func testRejectsWriteWhenLockedByESDE() {
        let url = makeTempGamelistURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        XCTAssertThrowsError(
            try GamelistStore.applyUpdate(
                GameMetadataUpdate(isFavorite: true),
                forNormalizedPath: "Game.sfc",
                defaultName: "Game",
                in: url,
                isWriteLocked: true
            )
        ) { error in
            XCTAssertEqual(error as? GamelistStoreError, .writeLockedByESDE)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testNormalizeGamelistPath() {
        XCTAssertEqual(GamelistStore.normalizeGamelistPath("./Sub\\Game.chd"), "Sub/Game.chd")
        XCTAssertEqual(GamelistStore.normalizeGamelistPath("././Game.sfc"), "Game.sfc")
        XCTAssertEqual(GamelistStore.normalizeGamelistPath("Game.sfc"), "Game.sfc")
    }
}
