import Foundation
import XCTest
@testable import RetroMacCore

private final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: (URLRequest) throws -> (Data, HTTPURLResponse)
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock()
        recordedRequests.append(request)
        lock.unlock()
        return try handler(request)
    }
}

final class ScraperTests: XCTestCase {
    func testTitleCleanerAndCRC32() {
        XCTAssertEqual(
            ROMTitleCleaner.cleanTitle(from: "Starlight_Drift (USA) (Rev 1) [!].sfc"),
            "Starlight Drift"
        )
        XCTAssertEqual(
            ROMTitleCleaner.cleanTitle(from: "Echo Station 9 (En,Fr,De) (Disc 1).chd"),
            "Echo Station 9"
        )
        // Standard IEEE CRC32 check vector for "123456789"
        XCTAssertEqual(ROMHashes.computeCRC32Hex(Data("123456789".utf8)), "cbf43926")
    }

    func testScreenScraperParsesLocalizedChineseResult() throws {
        let json = """
        {
          "response": {
            "jeu": {
              "noms": [
                { "region": "us", "text": "Starlight Drift" },
                { "region": "cn", "text": "星光漂移" }
              ],
              "synopsis": [
                { "langue": "en", "text": "Orbital racer." },
                { "langue": "zh", "text": "轨道竞速游戏。" }
              ],
              "note": { "text": "18" },
              "dates": [
                { "region": "us", "text": "1994-11-21" }
              ],
              "developpeur": { "text": "Kestrel" },
              "editeur": { "text": "Open Arcade" },
              "joueurs": { "text": "1-2" },
              "genres": [
                {
                  "noms": [
                    { "langue": "en", "text": "Racing" },
                    { "langue": "zh", "text": "竞速" }
                  ]
                }
              ],
              "medias": [
                { "type": "box-2D", "region": "us", "url": "https://example.com/cover-us.png" },
                { "type": "box-2D", "region": "cn", "url": "https://example.com/cover-cn.png" },
                { "type": "ss", "region": "wor", "url": "https://example.com/ss.png" }
              ]
            }
          }
        }
        """

        let provider = ScreenScraperProvider(transport: MockHTTPTransport { req in
            (Data(), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })

        let previousLang = RetroMacL10n.shared.language
        RetroMacL10n.shared.language = .zhHans
        defer { RetroMacL10n.shared.language = previousLang }

        let zhResult = try provider.parseResponse(data: Data(json.utf8), gameName: "Starlight", language: .defaultLanguageFirst)
        XCTAssertEqual(zhResult.name, "星光漂移")
        XCTAssertEqual(zhResult.description, "轨道竞速游戏。")
        XCTAssertEqual(zhResult.genre, "竞速")
        XCTAssertEqual(zhResult.rating ?? 0, 0.9, accuracy: 0.001)
        XCTAssertEqual(zhResult.developer, "Kestrel")
        XCTAssertEqual(zhResult.publisher, "Open Arcade")
        XCTAssertEqual(zhResult.players, "1-2")
        XCTAssertEqual(zhResult.artwork.coverURL?.absoluteString, "https://example.com/cover-cn.png")

        let enResult = try provider.parseResponse(data: Data(json.utf8), gameName: "Starlight", language: .englishFirst)
        XCTAssertEqual(enResult.name, "Starlight Drift")
        XCTAssertEqual(enResult.artwork.coverURL?.absoluteString, "https://example.com/cover-us.png")

        let legacyDecoded = try JSONDecoder().decode(ScraperLanguagePreference.self, from: Data("\"chineseFirst\"".utf8))
        XCTAssertEqual(legacyDecoded, .defaultLanguageFirst)
    }

    func testIGDBProviderAuthenticatesAndMapsGame() async throws {
        let transport = MockHTTPTransport { request in
            let url = request.url!
            if url.host == "id.twitch.tv" {
                let tokenJSON = #"{"access_token":"mock-token-123","expires_in":3600}"#
                return (
                    Data(tokenJSON.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                )
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer mock-token-123")
            let gamesJSON = """
            [
              {
                "name": "Amber Citadel",
                "summary": "Precision clockwork platformer.",
                "rating": 86.0,
                "first_release_date": 1700000000,
                "genres": [{ "name": "Platform" }],
                "involved_companies": [
                  { "developer": true, "publisher": false, "company": { "name": "Northwind" } },
                  { "developer": false, "publisher": true, "company": { "name": "Indie Press" } }
                ],
                "cover": { "image_id": "co1234" },
                "screenshots": [{ "image_id": "sc5678" }]
              }
            ]
            """
            return (
                Data(gamesJSON.utf8),
                HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let provider = IGDBScraperProvider(transport: transport)
        let config = ScraperConfiguration(
            provider: .igdb,
            igdb: IGDBCredentials(clientID: "cid", clientSecret: "csecret")
        )
        let game = GameEntry(
            systemName: "snes",
            romURL: URL(fileURLWithPath: "/ROMs/snes/Amber Citadel (USA).sfc"),
            relativePath: "Amber Citadel (USA).sfc",
            name: "Amber Citadel (USA)"
        )

        let result = try await provider.scrape(game: game, config: config)
        XCTAssertEqual(result.name, "Amber Citadel")
        XCTAssertEqual(result.developer, "Northwind")
        XCTAssertEqual(result.publisher, "Indie Press")
        XCTAssertEqual(result.genre, "Platform")
        XCTAssertEqual(result.rating ?? 0, 0.86, accuracy: 0.001)
        XCTAssertEqual(
            result.artwork.coverURL?.absoluteString,
            "https://images.igdb.com/igdb/image/upload/t_cover_big/co1234.jpg"
        )
        XCTAssertEqual(
            result.artwork.screenshotURL?.absoluteString,
            "https://images.igdb.com/igdb/image/upload/t_screenshot_big/sc5678.jpg"
        )
    }

    func testGameScraperServiceWritesMediaAndGamelistAndRespectsWriteLock() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("retromac-scrape-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let paths = ESDEPaths(
            esdeDataDirectory: root.appendingPathComponent("ES-DE"),
            romsDirectory: root.appendingPathComponent("ROMs"),
            mediaDirectory: root.appendingPathComponent("ES-DE/downloaded_media")
        )
        let game = GameEntry(
            systemName: "snes",
            romURL: paths.romsDirectory.appendingPathComponent("snes/Signal.sfc"),
            relativePath: "Signal.sfc",
            name: "Signal"
        )

        let fakeImageData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let transport = MockHTTPTransport { req in
            let response = HTTPURLResponse(
                url: req.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "image/png"]
            )!
            return (fakeImageData, response)
        }

        struct StubProvider: MetadataScraperProvider {
            func scrape(game _: GameEntry, config _: ScraperConfiguration) async throws -> ScrapedGameResult {
                ScrapedGameResult(
                    name: "信号传说",
                    description: "像素动作游戏",
                    details: ScrapedDetails(genre: "动作"),
                    artwork: ScrapedArtworkURLs(coverURL: URL(string: "https://example.com/box.png"))
                )
            }
        }

        let service = GameScraperService(transport: transport, fileManager: fm)
        let config = ScraperConfiguration(overwriteExistingMedia: true, overwriteExistingMetadata: true)

        // Locked state must throw immediately without writing anything
        do {
            _ = try await service.scrapeAndSave(
                game: game,
                paths: paths,
                config: config,
                writeLockState: WriteLockState(isESDERunning: true),
                providerOverride: StubProvider()
            )
            XCTFail("Expected writeLockedByESDE error")
        } catch let error as ScraperError {
            XCTAssertEqual(error, .writeLockedByESDE)
        }

        // Unlocked state saves artwork to canonical ES-DE path & writes gamelist.xml
        let updated = try await service.scrapeAndSave(
            game: game,
            paths: paths,
            config: config,
            writeLockState: WriteLockState(isESDERunning: false),
            providerOverride: StubProvider()
        )

        let expectedCover = paths.mediaDirectory.appendingPathComponent("snes/covers/Signal.png")
        XCTAssertTrue(fm.fileExists(atPath: expectedCover.path))
        XCTAssertEqual(updated.media.coverURL?.standardizedFileURL.path, expectedCover.standardizedFileURL.path)
        XCTAssertEqual(updated.name, "信号传说")

        let records = try GamelistStore.readRecords(from: paths.gamelistURL(for: "snes"))
        XCTAssertEqual(records["Signal.sfc"]?.name, "信号传说")
        XCTAssertEqual(records["Signal.sfc"]?.genre, "动作")
    }
}
