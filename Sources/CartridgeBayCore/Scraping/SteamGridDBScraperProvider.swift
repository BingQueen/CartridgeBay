import Foundation

/// High-resolution cover/hero/logo artwork scraper powered by SteamGridDB API v2.
/// Requires only a single free API Key from `https://www.steamgriddb.com/profile/preferences/api`.
public struct SteamGridDBScraperProvider: MetadataScraperProvider, Sendable {
    private static let apiBase = "https://www.steamgriddb.com/api/v2"
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public func scrape(game: GameEntry, config: ScraperConfiguration) async throws -> ScrapedGameResult {
        let apiKey = config.steamGridDBAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw ScraperError.missingCredentials("SteamGridDB API Key")
        }

        let rawStem = game.romURL.deletingPathExtension().lastPathComponent
        let customScrapeTitle = game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let queryTitle: String
        if !customScrapeTitle.isEmpty {
            queryTitle = ROMTitleCleaner.cleanTitle(from: customScrapeTitle)
        } else {
            let hasCustomName = !game.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && game.name != rawStem
            queryTitle = hasCustomName
                ? ROMTitleCleaner.cleanTitle(from: game.name)
                : ROMTitleCleaner.cleanTitle(from: rawStem)
        }
        let effectiveQuery = queryTitle.isEmpty ? game.name : queryTitle

        guard let encoded = effectiveQuery.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let searchURL = URL(string: "\(Self.apiBase)/search/autocomplete/\(encoded)") else {
            throw ScraperError.notFound(effectiveQuery)
        }

        let searchData = try await sendAuthorizedGET(url: searchURL, apiKey: apiKey)
        guard let searchJSON = try? JSONSerialization.jsonObject(with: searchData) as? [String: Any],
              let games = searchJSON["data"] as? [[String: Any]],
              let firstGame = games.first,
              let gameID = firstGame["id"] as? Int else {
            throw ScraperError.notFound(effectiveQuery)
        }

        let matchedName = firstGame["name"] as? String

        async let coverURL = fetchFirstAssetURL(
            endpoint: "\(Self.apiBase)/grids/game/\(gameID)?dimensions=600x900",
            fallbackEndpoint: "\(Self.apiBase)/grids/game/\(gameID)",
            apiKey: apiKey
        )
        async let fanartURL = fetchFirstAssetURL(
            endpoint: "\(Self.apiBase)/heroes/game/\(gameID)",
            fallbackEndpoint: nil,
            apiKey: apiKey
        )
        async let marqueeURL = fetchFirstAssetURL(
            endpoint: "\(Self.apiBase)/logos/game/\(gameID)",
            fallbackEndpoint: nil,
            apiKey: apiKey
        )

        let artwork = ScrapedArtworkURLs(
            coverURL: await coverURL,
            marqueeURL: await marqueeURL,
            fanartURL: await fanartURL
        )

        guard artwork.coverURL != nil || artwork.fanartURL != nil || artwork.marqueeURL != nil else {
            throw ScraperError.notFound(effectiveQuery)
        }

        return ScrapedGameResult(
            name: matchedName,
            artwork: artwork
        )
    }

    private func sendAuthorizedGET(url: URL, apiKey: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)
        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, "SteamGridDB API")
        }
        return data
    }

    private func fetchFirstAssetURL(
        endpoint: String,
        fallbackEndpoint: String?,
        apiKey: String
    ) async -> URL? {
        if let url = URL(string: endpoint),
           let data = try? await sendAuthorizedGET(url: url, apiKey: apiKey),
           let parsed = Self.extractFirstImageURL(from: data) {
            return parsed
        }
        if let fallbackEndpoint,
           let url = URL(string: fallbackEndpoint),
           let data = try? await sendAuthorizedGET(url: url, apiKey: apiKey),
           let parsed = Self.extractFirstImageURL(from: data) {
            return parsed
        }
        return nil
    }

    static func extractFirstImageURL(from data: Data) -> URL? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else {
            return nil
        }
        for item in items {
            if let raw = item["url"] as? String, let url = URL(string: raw) {
                return url
            }
        }
        return nil
    }
}
