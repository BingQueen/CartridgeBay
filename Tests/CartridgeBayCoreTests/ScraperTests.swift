import Foundation
import XCTest
@testable import CartridgeBayCore

private final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let handler: (URLRequest) throws -> (Data, HTTPURLResponse)
    private(set) var recordedRequests: [URLRequest] = []

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock {
            recordedRequests.append(request)
        }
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

        let previousLang = CartridgeBayL10n.shared.language
        CartridgeBayL10n.shared.language = .zhHans
        defer { CartridgeBayL10n.shared.language = previousLang }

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
            credentials: .init(igdb: IGDBCredentials(clientID: "cid", clientSecret: "csecret"))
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
        let root = fm.temporaryDirectory.appendingPathComponent("cartridgebay-scrape-\(UUID().uuidString)", isDirectory: true)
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

    func testLibretroThumbnailProviderMatchesIndexWithoutAPIKey() async throws {
        let indexHTML = """
        <html><body>
        <a href="Super%20Mario%20Bros.%20(World).png">Super Mario Bros. (World).png</a>
        <a href="Contra%20(USA).png">Contra (USA).png</a>
        </body></html>
        """

        let transport = MockHTTPTransport { req in
            if req.httpMethod == "HEAD" {
                return (Data(), HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            return (
                Data(indexHTML.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let provider = LibretroThumbnailScraperProvider(transport: transport)
        let game = GameEntry(
            systemName: "nes",
            romURL: URL(fileURLWithPath: "/tmp/Super Mario Bros [Rev A].nes"),
            relativePath: "Super Mario Bros [Rev A].nes",
            name: "Super Mario Bros"
        )
        let config = ScraperConfiguration(provider: .libretroThumbnails)
        XCTAssertTrue(config.hasActiveCredentials)

        let result = try await provider.scrape(game: game, config: config)
        XCTAssertEqual(
            result.artwork.coverURL?.lastPathComponent,
            "Super Mario Bros. (World).png"
        )
        XCTAssertEqual(
            result.artwork.screenshotURL?.lastPathComponent,
            "Super Mario Bros. (World).png"
        )
    }

    func testSteamGridDBProviderFetchesGridHeroAndLogo() async throws {
        let transport = MockHTTPTransport { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer test-sgdb-key")
            let path = req.url!.path
            if path.contains("/search/autocomplete/") {
                let json = #"{"success":true,"data":[{"id":42,"name":"Chrono Trigger"}]}"#
                return (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            if path.contains("/grids/game/42") {
                let json = #"{"success":true,"data":[{"url":"https://cdn2.steamgriddb.com/grid/42.png"}]}"#
                return (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            if path.contains("/heroes/game/42") {
                let json = #"{"success":true,"data":[{"url":"https://cdn2.steamgriddb.com/hero/42.png"}]}"#
                return (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let json = #"{"success":true,"data":[{"url":"https://cdn2.steamgriddb.com/logo/42.png"}]}"#
            return (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        let provider = SteamGridDBScraperProvider(transport: transport)
        let game = GameEntry(
            systemName: "snes",
            romURL: URL(fileURLWithPath: "/tmp/Chrono Trigger (USA).sfc"),
            relativePath: "Chrono Trigger (USA).sfc",
            name: "Chrono Trigger"
        )
        let config = ScraperConfiguration(provider: .steamGridDB, credentials: .init(steamGridDBAPIKey: "test-sgdb-key"))
        XCTAssertTrue(config.hasActiveCredentials)

        let result = try await provider.scrape(game: game, config: config)
        XCTAssertEqual(result.name, "Chrono Trigger")
        XCTAssertEqual(result.artwork.coverURL?.absoluteString, "https://cdn2.steamgriddb.com/grid/42.png")
        XCTAssertEqual(result.artwork.fanartURL?.absoluteString, "https://cdn2.steamgriddb.com/hero/42.png")
        XCTAssertEqual(result.artwork.marqueeURL?.absoluteString, "https://cdn2.steamgriddb.com/logo/42.png")
    }

    func testLibretroDATMatcherResolvesChineseNESRomViaHeaderlessCRC32() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("cartridgebay-dat-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        // Build a synthetic iNES ROM: 16-byte "NES\x1A" header + payload "123456789" (CRC32 = cbf43926).
        var romBytes = Data([0x4E, 0x45, 0x53, 0x1A])
        romBytes.append(Data(repeating: 0x00, count: 12))
        romBytes.append(Data("123456789".utf8))
        let romURL = root.appendingPathComponent("超级玛丽.nes")
        try romBytes.write(to: romURL)

        let datContent = """
        clrmamepro (
            name "Nintendo - Nintendo Entertainment System"
        )

        game (
            name "Super Mario Bros. (World)"
            rom ( name "Super Mario Bros. (World).nes" size 9 crc CBF43926 )
        )
        """

        let transport = MockHTTPTransport { req in
            (
                Data(datContent.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let matcher = LibretroDATMatcher(
            transport: transport,
            cacheDirectory: root.appendingPathComponent("dat-cache", isDirectory: true),
            fileManager: fm
        )
        let game = GameEntry(
            systemName: "nes",
            romURL: romURL,
            relativePath: "超级玛丽.nes",
            name: "超级玛丽"
        )

        let canonical = await matcher.lookupCanonicalTitle(for: game)
        XCTAssertEqual(canonical, "Super Mario Bros. (World)")
    }

    func testGameScraperPreservesDecoupledDisplayNameAndCascadesFallback() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("cartridgebay-decoupled-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let paths = ESDEPaths(
            esdeDataDirectory: root.appendingPathComponent("ES-DE"),
            romsDirectory: root.appendingPathComponent("ROMs"),
            mediaDirectory: root.appendingPathComponent("ES-DE/downloaded_media")
        )
        let romURL = paths.romsDirectory.appendingPathComponent("snes/时空之轮.sfc")
        try fm.createDirectory(at: romURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("rom-payload".utf8).write(to: romURL)

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let transport = MockHTTPTransport { req in
            let url = req.url!
            let host = url.host ?? ""
            // Primary SteamGridDB returns empty search -> triggers cascade fallback to Libretro Thumbnails.
            if host.contains("steamgriddb.com") {
                let json = #"{"success":true,"data":[]}"#
                return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            if host.contains("thumbnails.libretro.com") {
                if req.httpMethod == "HEAD" && url.path.contains("Named_Boxarts/Chrono Trigger.png") {
                    return (Data(), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"])!)
                }
                if req.httpMethod == "GET" && url.path.contains("Named_Boxarts/Chrono Trigger.png") {
                    return (fakePNG, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"])!)
                }
                return (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            return (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }

        let game = GameEntry(
            systemName: "snes",
            romURL: romURL,
            relativePath: "时空之轮.sfc",
            name: "时空之轮"
        ) {
            $0.scrapeTitle = "Chrono Trigger"
        }
        let config = ScraperConfiguration(
            provider: .steamGridDB,
            overwriteExistingMedia: true,
            overwriteExistingMetadata: true,
            enableMultiSourceFallback: true,
            credentials: .init(steamGridDBAPIKey: "fake-key")
        )

        let service = GameScraperService(
            transport: transport,
            fileManager: fm,
            datMatcher: LibretroDATMatcher(transport: transport, cacheDirectory: root.appendingPathComponent("dat"), fileManager: fm)
        )
        let updated = try await service.scrapeAndSave(
            game: game,
            paths: paths,
            config: config,
            writeLockState: WriteLockState(isESDERunning: false)
        )

        // Display name remains Chinese because scrapeTitle was explicitly decoupled.
        XCTAssertEqual(updated.name, "时空之轮")
        XCTAssertEqual(updated.scrapeTitle, "Chrono Trigger")
        XCTAssertNotNil(updated.media.coverURL)

        let records = try GamelistStore.readRecords(from: paths.gamelistURL(for: "snes"))
        XCTAssertEqual(records["时空之轮.sfc"]?.name, "时空之轮")
    }

    func testLibretroThumbnailProviderFallsBackToGitHubRawAndMatchesTekken6() async throws {
        let fm = FileManager.default
        let cacheDir = fm.temporaryDirectory.appendingPathComponent("cartridgebay-gh-dat-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: cacheDir) }

        let redumpDAT = """
        clrmamepro (
            name "Sony - PlayStation Portable"
        )
        game (
            name "Tekken 6 (USA) (En,Ja,Fr,De,Es,It,Ko,Ru)"
            rom ( name "Tekken 6 (USA) (En,Ja,Fr,De,Es,It,Ko,Ru).iso" size 100 crc 12345678 )
        )
        """

        let transport = MockHTTPTransport { req in
            let url = req.url!
            if url.host == "thumbnails.libretro.com" {
                // Simulate official thumbnails.libretro.com outage (404)
                return (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            if url.path.contains("/metadat/redump/Sony - PlayStation Portable.dat") {
                return (Data(redumpDAT.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            if req.httpMethod == "HEAD",
               url.path.contains("Sony_-_PlayStation_Portable/master/Named_Boxarts/Tekken 6 (USA) (En,Ja,Fr,De,Es,It,Ko,Ru).png") {
                return (Data(), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            return (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }

        let datMatcher = LibretroDATMatcher(transport: transport, cacheDirectory: cacheDir, fileManager: fm)
        let provider = LibretroThumbnailScraperProvider(transport: transport, datMatcher: datMatcher)
        let game = GameEntry(
            systemName: "psp",
            romURL: URL(fileURLWithPath: "/tmp/Tekken6.iso"),
            relativePath: "Tekken6.iso",
            name: "Tekken6"
        )
        let result = try await provider.scrape(game: game, config: ScraperConfiguration(provider: .libretroThumbnails))
        XCTAssertEqual(
            result.artwork.coverURL?.absoluteString,
            "https://raw.githubusercontent.com/libretro-thumbnails/Sony_-_PlayStation_Portable/master/Named_Boxarts/Tekken%206%20(USA)%20(En,Ja,Fr,De,Es,It,Ko,Ru).png"
        )
    }
}
