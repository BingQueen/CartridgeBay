import Foundation
import XCTest
@testable import CartridgeBayCore

final class GamelistStoreTests: XCTestCase {
    private func makeTempGamelistURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-gamelist-\(UUID().uuidString)", isDirectory: true)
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
            GameMetadataUpdate { update in
                update.isFavorite = true
                update.playCount = 4
                update.lastPlayed = playedAt
                update.gameTimeMinutes = 45
            },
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
            GameMetadataUpdate { update in
                update.isFavorite = true
                update.altEmulator = "Snes9x (Standalone)"
            },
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
                GameMetadataUpdate { update in
                    update.isFavorite = true
                },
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

    func testEditsMetadataFieldsAndClearsEmptyValuesLosslessly() throws {
        let url = makeTempGamelistURL()
        let parent = url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let originalXML = """
        <?xml version="1.0"?>
        <gameList>
          <game>
            <path>./Kuroi Signal.sfc</path>
            <name>Kuroi Signal</name>
            <developer>Old Dev</developer>
            <rating>0.50</rating>
            <kidgame>true</kidgame>
          </game>
        </gameList>
        """
        try Data(originalXML.utf8).write(to: url)

        let releaseDate = try XCTUnwrap(GamelistDateFormatter.parse("20240615T000000"))
        try GamelistStore.applyUpdate(
            GameMetadataUpdate { update in
                update.name = "黑色信号"
                update.description = "复古横向卷轴射击游戏。"
                update.genre = "射击"
                update.developer = ""
                update.publisher = "Homebrew Press"
                update.players = "1-2"
                update.rating = 0.92
                update.releaseDate = releaseDate
                update.isFavorite = true
            },
            forNormalizedPath: "Kuroi Signal.sfc",
            defaultName: "Kuroi Signal",
            in: url,
            isWriteLocked: false
        )

        let xmlText = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(xmlText.contains("<kidgame>true</kidgame>"))

        let record = try XCTUnwrap(GamelistStore.readRecords(from: url)["Kuroi Signal.sfc"])
        XCTAssertEqual(record.name, "黑色信号")
        XCTAssertEqual(record.description, "复古横向卷轴射击游戏。")
        XCTAssertEqual(record.genre, "射击")
        XCTAssertNil(record.developer)
        XCTAssertEqual(record.publisher, "Homebrew Press")
        XCTAssertEqual(record.players, "1-2")
        XCTAssertEqual(record.rating ?? 0, 0.92, accuracy: 0.001)
        XCTAssertEqual(record.releaseDate, releaseDate)
        XCTAssertTrue(record.isFavorite)
    }
}
