import Foundation

/// Metadata & artwork scraper backed by IGDB v4 (Twitch OAuth2 client credentials).
public struct IGDBScraperProvider: MetadataScraperProvider {
    public static let platformIDMap: [String: Int] = [
        "nes": 18,
        "famicom": 18,
        "fds": 51,
        "snes": 19,
        "sfc": 19,
        "n64": 4,
        "gc": 21,
        "gamecube": 21,
        "wii": 5,
        "wiiu": 41,
        "virtualboy": 87,
        "gb": 33,
        "gbc": 22,
        "gba": 24,
        "nds": 20,
        "n3ds": 37,
        "3ds": 37,
        "psx": 7,
        "ps1": 7,
        "ps2": 8,
        "ps3": 9,
        "psp": 38,
        "psvita": 46,
        "vita": 46,
        "xbox": 11,
        "megadrive": 29,
        "genesis": 29,
        "segacd": 78,
        "megacd": 78,
        "sega32x": 30,
        "mastersystem": 64,
        "gamegear": 35,
        "saturn": 32,
        "dreamcast": 23,
        "naomi": 52,
        "arcade": 52,
        "fbneo": 52,
        "cps": 52,
        "cps1": 52,
        "cps2": 52,
        "cps3": 52,
        "mame": 52,
        "neogeo": 80,
        "neogeocd": 136,
        "ngp": 119,
        "ngpc": 120,
        "wonderswan": 57,
        "wonderswancolor": 123,
        "pcengine": 86,
        "tg16": 86,
        "pcenginecd": 150,
        "tg-cd": 150,
        "atari2600": 59,
        "atari7800": 60,
        "atarilynx": 61,
        "msx": 27,
        "msx2": 53
    ]

    private actor TokenCache {
        var token: String?
        var expiresAt: Date?
        var clientID: String?

        func validToken(for clientID: String) -> String? {
            guard self.clientID == clientID,
                  let token,
                  let expiresAt,
                  expiresAt > Date().addingTimeInterval(60) else {
                return nil
            }
            return token
        }

        func store(token: String, expiresIn: TimeInterval, for clientID: String) {
            self.clientID = clientID
            self.token = token
            self.expiresAt = Date().addingTimeInterval(expiresIn)
        }
    }

    private let transport: HTTPTransport
    private let tokenEndpointURL: URL
    private let gamesEndpointURL: URL
    private let tokenCache = TokenCache()

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        tokenEndpointURL: URL? = nil,
        gamesEndpointURL: URL? = nil
    ) {
        self.transport = transport
        if let tokenEndpointURL {
            self.tokenEndpointURL = tokenEndpointURL
        } else {
            var comps = URLComponents()
            comps.scheme = "https"
            comps.host = "id.twitch.tv"
            comps.path = "/oauth2/token"
            self.tokenEndpointURL = comps.url!
        }
        if let gamesEndpointURL {
            self.gamesEndpointURL = gamesEndpointURL
        } else {
            var comps = URLComponents()
            comps.scheme = "https"
            comps.host = "api.igdb.com"
            comps.path = "/v4/games"
            self.gamesEndpointURL = comps.url!
        }
    }

    public func scrape(game: GameEntry, config: ScraperConfiguration) async throws -> ScrapedGameResult {
        let clientID = config.igdbClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let clientSecret = config.igdbClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty, !clientSecret.isEmpty else {
            throw ScraperError.missingCredentials(
                CartridgeBayL10n.tr("error.scraper.igdbMissingCreds", "请填写 Twitch/IGDB Client ID 与 Client Secret。")
            )
        }

        let explicitScrapeTitle = game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let primarySource = explicitScrapeTitle.isEmpty ? game.name : explicitScrapeTitle
        let cleanedTitle = ROMTitleCleaner.cleanTitle(from: primarySource)
        let searchQuery = cleanedTitle.isEmpty ? ROMTitleCleaner.cleanTitle(from: game.romURL.lastPathComponent) : cleanedTitle
        guard !searchQuery.isEmpty else {
            throw ScraperError.notFound(game.name)
        }

        let token = try await fetchAccessToken(clientID: clientID, clientSecret: clientSecret)
        let platformID = Self.platformIDMap[game.systemName.lowercased()]

        var candidates = try await queryGames(
            search: searchQuery,
            platformID: platformID,
            clientID: clientID,
            token: token
        )
        if candidates.isEmpty && platformID != nil {
            candidates = try await queryGames(
                search: searchQuery,
                platformID: nil,
                clientID: clientID,
                token: token
            )
        }

        guard let best = Self.pickBestCandidate(candidates, targetTitle: searchQuery) else {
            throw ScraperError.notFound(searchQuery)
        }

        return Self.mapCandidate(best)
    }

    private func fetchAccessToken(clientID: String, clientSecret: String) async throws -> String {
        if let cached = await tokenCache.validToken(for: clientID) {
            return cached
        }

        guard var components = URLComponents(url: tokenEndpointURL, resolvingAgainstBaseURL: false) else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.scraper.igdbBadOAuthURL", "无法构建 Twitch OAuth URL"))
        }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "client_secret", value: clientSecret),
            URLQueryItem(name: "grant_type", value: "client_credentials")
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20

        let (data, response) = try await transport.send(request)
        guard (200...299).contains(response.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw ScraperError.httpError(
                response.statusCode,
                CartridgeBayL10n.fmt("error.scraper.igdbOAuthFailed", "Twitch OAuth 失败：%@", String(body.prefix(120)))
            )
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.scraper.igdbNoToken", "无法读取 Twitch access_token"))
        }
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        await tokenCache.store(token: token, expiresIn: expiresIn, for: clientID)
        return token
    }

    private func queryGames(
        search: String,
        platformID: Int?,
        clientID: String,
        token: String
    ) async throws -> [[String: Any]] {
        let escaped = search.replacingOccurrences(of: "\"", with: "\\\"")
        var body = """
        search "\(escaped)";
        fields name, summary, rating, first_release_date, genres.name, involved_companies.developer, involved_companies.publisher, involved_companies.company.name, cover.image_id, screenshots.image_id, artworks.image_id;
        """
        if let platformID {
            body += "\nwhere platforms = (\(platformID));"
        }
        body += "\nlimit 8;"

        var request = URLRequest(url: gamesEndpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.setValue(clientID, forHTTPHeaderField: "Client-ID")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = body.data(using: .utf8)

        let (data, response) = try await transport.send(request)
        guard (200...299).contains(response.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw ScraperError.httpError(response.statusCode, String(text.prefix(160)))
        }

        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.scraper.igdbNotArray", "IGDB 响应不是 JSON 数组"))
        }
        return array
    }

    private static func pickBestCandidate(_ candidates: [[String: Any]], targetTitle: String) -> [String: Any]? {
        guard !candidates.isEmpty else { return nil }
        let targetKey = ROMTitleCleaner.matchKey(targetTitle)
        return candidates.max { lhs, rhs in
            score(lhs, targetKey: targetKey) < score(rhs, targetKey: targetKey)
        }
    }

    private static func score(_ candidate: [String: Any], targetKey: String) -> Int {
        guard let name = candidate["name"] as? String else { return 0 }
        let key = ROMTitleCleaner.matchKey(name)
        var points = 0
        if key == targetKey {
            points += 100
        } else if key.hasPrefix(targetKey) || targetKey.hasPrefix(key) {
            points += 60
        } else if key.contains(targetKey) || targetKey.contains(key) {
            points += 35
        }
        if candidate["cover"] != nil {
            points += 15
        }
        if candidate["summary"] != nil {
            points += 5
        }
        return points
    }

    private static func mapCandidate(_ item: [String: Any]) -> ScrapedGameResult {
        let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = (item["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rating = (item["rating"] as? NSNumber).map { min(1.0, max(0.0, $0.doubleValue / 100.0)) }
        let releaseDate = (item["first_release_date"] as? NSNumber).map {
            Date(timeIntervalSince1970: $0.doubleValue)
        }

        let genres = item["genres"] as? [[String: Any]] ?? []
        let genreName = genres.compactMap { $0["name"] as? String }.first

        let companies = item["involved_companies"] as? [[String: Any]] ?? []
        let developer = companies.first { ($0["developer"] as? Bool) == true }
            .flatMap { ($0["company"] as? [String: Any])?["name"] as? String }
        let publisher = companies.first { ($0["publisher"] as? Bool) == true }
            .flatMap { ($0["company"] as? [String: Any])?["name"] as? String }

        let coverID = (item["cover"] as? [String: Any])?["image_id"] as? String
        let screenshotID = (item["screenshots"] as? [[String: Any]])?.first?["image_id"] as? String
        let fanartID = (item["artworks"] as? [[String: Any]])?.first?["image_id"] as? String

        let artwork = ScrapedArtworkURLs(
            coverURL: coverID.flatMap { URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big/\($0).jpg") },
            screenshotURL: screenshotID.flatMap { URL(string: "https://images.igdb.com/igdb/image/upload/t_screenshot_big/\($0).jpg") },
            fanartURL: fanartID.flatMap { URL(string: "https://images.igdb.com/igdb/image/upload/t_1080p/\($0).jpg") }
        )

        return ScrapedGameResult(
            name: name,
            description: summary,
            rating: rating,
            releaseDate: releaseDate,
            details: ScrapedDetails(
                developer: developer,
                publisher: publisher,
                genre: genreName,
                players: nil
            ),
            artwork: artwork
        )
    }
}
