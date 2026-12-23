import Foundation

/// Metadata & artwork scraper backed by ScreenScraper API v2 (`jeuInfos.php`).
public struct ScreenScraperProvider: MetadataScraperProvider {
    public static let systemIDMap: [String: Int] = [
        "nes": 3,
        "famicom": 3,
        "fds": 106,
        "snes": 4,
        "sfc": 4,
        "n64": 14,
        "gc": 13,
        "gamecube": 13,
        "wii": 16,
        "wiiu": 18,
        "virtualboy": 11,
        "gb": 9,
        "gbc": 10,
        "gba": 12,
        "nds": 15,
        "n3ds": 17,
        "3ds": 17,
        "psx": 57,
        "ps1": 57,
        "ps2": 58,
        "ps3": 59,
        "psp": 61,
        "psvita": 62,
        "vita": 62,
        "xbox": 32,
        "megadrive": 1,
        "genesis": 1,
        "segacd": 20,
        "megacd": 20,
        "sega32x": 19,
        "mastersystem": 2,
        "gamegear": 21,
        "saturn": 22,
        "dreamcast": 23,
        "naomi": 56,
        "arcade": 75,
        "fbneo": 75,
        "cps": 75,
        "cps1": 75,
        "cps2": 75,
        "cps3": 75,
        "mame": 75,
        "neogeo": 142,
        "neogeocd": 70,
        "ngp": 25,
        "ngpc": 82,
        "wonderswan": 45,
        "wonderswancolor": 46,
        "pcengine": 31,
        "tg16": 31,
        "pcenginecd": 114,
        "tg-cd": 114,
        "atari2600": 26,
        "atari7800": 41,
        "atarilynx": 28,
        "msx": 113,
        "msx2": 116
    ]

    private let transport: HTTPTransport
    private let endpointURL: URL

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        endpointURL: URL? = nil
    ) {
        self.transport = transport
        if let endpointURL {
            self.endpointURL = endpointURL
        } else {
            var comps = URLComponents()
            comps.scheme = "https"
            comps.host = "api.screenscraper.fr"
            comps.path = "/api2/jeuInfos.php"
            self.endpointURL = comps.url!
        }
    }

    public func scrape(game: GameEntry, config: ScraperConfiguration) async throws -> ScrapedGameResult {
        let devID = config.screenScraperDevID.trimmingCharacters(in: .whitespacesAndNewlines)
        let devPassword = config.screenScraperDevPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !devID.isEmpty, !devPassword.isEmpty else {
            throw ScraperError.missingCredentials(
                CartridgeBayL10n.tr("error.scraper.ssMissingCreds", "请填写 ScreenScraper Dev ID 与 Dev Password。")
            )
        }

        let sysKey = game.systemName.lowercased()
        guard let systemID = Self.systemIDMap[sysKey] else {
            throw ScraperError.unsupportedSystem(game.systemName)
        }

        guard var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.scraper.ssBadURL", "无法构建 ScreenScraper 请求 URL"))
        }
        let explicitScrapeTitle = game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let romNomValue: String
        if !explicitScrapeTitle.isEmpty {
            let ext = game.romURL.pathExtension
            romNomValue = ext.isEmpty ? explicitScrapeTitle : "\(explicitScrapeTitle).\(ext)"
        } else {
            romNomValue = game.romURL.lastPathComponent
        }
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "devid", value: devID),
            URLQueryItem(name: "devpassword", value: devPassword),
            URLQueryItem(name: "softname", value: "CartridgeBay"),
            URLQueryItem(name: "output", value: "json"),
            URLQueryItem(name: "systemeid", value: String(systemID)),
            URLQueryItem(name: "romnom", value: romNomValue)
        ]

        let ssid = config.screenScraperUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let ssPassword = config.screenScraperPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ssid.isEmpty {
            queryItems.append(URLQueryItem(name: "ssid", value: ssid))
        }
        if !ssPassword.isEmpty {
            queryItems.append(URLQueryItem(name: "sspassword", value: ssPassword))
        }

        if let hashes = ROMHashes.compute(for: game.romURL) {
            queryItems.append(URLQueryItem(name: "romtaille", value: String(hashes.fileSize)))
            if let crc = hashes.crc32 { queryItems.append(URLQueryItem(name: "crc", value: crc)) }
        }

        components.queryItems = queryItems
        guard let requestURL = components.url else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.scraper.ssBadURL", "无法构建 ScreenScraper 请求 URL"))
        }

        var request = URLRequest(url: requestURL)
        request.timeoutInterval = 25

        let (data, response) = try await transport.send(request)
        if response.statusCode == 404 {
            throw ScraperError.notFound(game.name)
        }
        guard (200...299).contains(response.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ScraperError.httpError(response.statusCode, String(body.prefix(160)))
        }

        return try parseResponse(data: data, gameName: game.name, language: config.languagePreference)
    }

    public func parseResponse(
        data: Data,
        gameName: String,
        language: ScraperLanguagePreference
    ) throws -> ScrapedGameResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseObj = root["response"] as? [String: Any],
              let jeu = responseObj["jeu"] as? [String: Any] else {
            throw ScraperError.notFound(gameName)
        }

        let regionOrder = Self.regionPriority(for: language)
        let langOrder = Self.languagePriority(for: language)

        let name = Self.pickLocalizedText(
            from: jeu["noms"] as? [[String: Any]],
            key: "region",
            priority: regionOrder
        )
        let description = Self.pickLocalizedText(
            from: jeu["synopsis"] as? [[String: Any]],
            key: "langue",
            priority: langOrder
        )

        var rating: Double?
        if let noteObj = jeu["note"] as? [String: Any],
           let text = noteObj["text"] as? String,
           let rawScore = Double(text) {
            rating = min(1.0, max(0.0, rawScore / 20.0))
        }

        let releaseDate = Self.parseReleaseDate(from: jeu["dates"] as? [[String: Any]], priority: regionOrder)
        let developer = (jeu["developpeur"] as? [String: Any])?["text"] as? String
        let publisher = (jeu["editeur"] as? [String: Any])?["text"] as? String
        let players = (jeu["joueurs"] as? [String: Any])?["text"] as? String

        var genre: String?
        if let genres = jeu["genres"] as? [[String: Any]], let firstGenre = genres.first {
            genre = Self.pickLocalizedText(
                from: firstGenre["noms"] as? [[String: Any]],
                key: "langue",
                priority: langOrder
            )
        }

        let medias = jeu["medias"] as? [[String: Any]] ?? []
        let artwork = ScrapedArtworkURLs(
            coverURL: Self.pickMediaURL(from: medias, type: "box-2D", regionOrder: regionOrder),
            box3DURL: Self.pickMediaURL(from: medias, type: "box-3D", regionOrder: regionOrder),
            screenshotURL: Self.pickMediaURL(from: medias, type: "ss", regionOrder: regionOrder),
            marqueeURL: Self.pickMediaURL(from: medias, type: "wheel", regionOrder: regionOrder),
            fanartURL: Self.pickMediaURL(from: medias, type: "fanart", regionOrder: regionOrder)
        )

        return ScrapedGameResult(
            name: name,
            description: description,
            rating: rating,
            releaseDate: releaseDate,
            details: ScrapedDetails(
                developer: developer,
                publisher: publisher,
                genre: genre,
                players: players
            ),
            artwork: artwork
        )
    }

    private static func resolvedDefaultLanguage() -> AppLanguage {
        let active = CartridgeBayL10n.shared.language
        if active != .system {
            return active
        }
        let preferred = (Locale.preferredLanguages.first ?? "en").lowercased()
        if preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh-tw") || preferred.hasPrefix("zh-hk") {
            return .zhHant
        }
        if preferred.hasPrefix("zh") {
            return .zhHans
        }
        if preferred.hasPrefix("ja") {
            return .ja
        }
        if preferred.hasPrefix("ko") {
            return .ko
        }
        return .en
    }

    private static func regionPriority(for preference: ScraperLanguagePreference) -> [String] {
        switch preference {
        case .defaultLanguageFirst:
            switch resolvedDefaultLanguage() {
            case .zhHans, .system:
                return ["cn", "tw", "hk", "asi", "us", "wor", "eu", "jp"]
            case .zhHant:
                return ["tw", "hk", "cn", "asi", "us", "wor", "eu", "jp"]
            case .ja:
                return ["jp", "asi", "wor", "us", "eu", "cn", "tw"]
            case .ko:
                return ["kr", "asi", "us", "wor", "jp", "eu", "cn"]
            case .en:
                return ["us", "wor", "eu", "uk", "jp", "cn", "tw"]
            }
        case .englishFirst:
            return ["us", "wor", "eu", "uk", "jp", "cn", "tw"]
        case .original:
            return ["jp", "wor", "us", "eu", "cn", "tw"]
        }
    }

    private static func languagePriority(for preference: ScraperLanguagePreference) -> [String] {
        switch preference {
        case .defaultLanguageFirst:
            switch resolvedDefaultLanguage() {
            case .zhHans, .zhHant, .system:
                return ["zh", "cn", "en", "jp", "fr", "es"]
            case .ja:
                return ["jp", "ja", "en", "zh", "fr", "es"]
            case .ko:
                return ["ko", "kr", "en", "jp", "zh", "fr"]
            case .en:
                return ["en", "jp", "zh", "cn", "fr", "es"]
            }
        case .englishFirst:
            return ["en", "zh", "cn", "jp", "fr", "es"]
        case .original:
            return ["jp", "en", "zh", "cn", "fr", "es"]
        }
    }

    private static func pickLocalizedText(
        from items: [[String: Any]]?,
        key: String,
        priority: [String]
    ) -> String? {
        guard let items, !items.isEmpty else { return nil }
        for code in priority {
            if let match = items.first(where: { ($0[key] as? String)?.lowercased() == code }),
               let text = (match["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
            }
        }
        return items.compactMap { ($0["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
    }

    private static func parseReleaseDate(from items: [[String: Any]]?, priority: [String]) -> Date? {
        guard let rawDate = pickLocalizedText(from: items, key: "region", priority: priority) else {
            return nil
        }
        let formats = ["yyyy-MM-dd", "yyyy-MM", "yyyy"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        for format in formats {
            formatter.dateFormat = format
            if let parsed = formatter.date(from: rawDate) {
                return parsed
            }
        }
        return nil
    }

    private static func pickMediaURL(
        from medias: [[String: Any]],
        type: String,
        regionOrder: [String]
    ) -> URL? {
        let matching = medias.filter { ($0["type"] as? String)?.lowercased() == type.lowercased() }
        guard !matching.isEmpty else { return nil }

        for region in regionOrder {
            if let hit = matching.first(where: { ($0["region"] as? String)?.lowercased() == region }),
               let rawURL = hit["url"] as? String,
               let url = URL(string: rawURL) {
                return url
            }
        }
        return matching.compactMap { ($0["url"] as? String).flatMap(URL.init(string:)) }.first
    }
}
