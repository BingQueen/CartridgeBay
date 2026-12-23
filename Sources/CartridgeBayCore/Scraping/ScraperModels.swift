import Foundation

public enum ScraperProviderKind: String, Sendable, Codable, CaseIterable, Identifiable {
    case libretroThumbnails
    case steamGridDB
    case igdb
    case screenScraper

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .libretroThumbnails:
            return CartridgeBayL10n.tr("scraper.provider.libretro", "Libretro 官方图库（免 Key）")
        case .steamGridDB:
            return CartridgeBayL10n.tr("scraper.provider.steamgriddb", "SteamGridDB（高清封面）")
        case .igdb:
            return "IGDB (Twitch)"
        case .screenScraper:
            return "ScreenScraper"
        }
    }
}

public enum ScraperLanguagePreference: String, Sendable, Codable, CaseIterable, Identifiable {
    case defaultLanguageFirst
    case englishFirst
    case original

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .defaultLanguageFirst:
            return CartridgeBayL10n.tr("scraper.lang.defaultFirst", "默认语言优先")
        case .englishFirst:
            return CartridgeBayL10n.tr("scraper.lang.enFirst", "英文优先")
        case .original:
            return CartridgeBayL10n.tr("scraper.lang.original", "原版 / 日版优先")
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "chineseFirst" {
            self = .defaultLanguageFirst
        } else if let value = Self(rawValue: raw) {
            self = value
        } else {
            self = .defaultLanguageFirst
        }
    }
}

/// Grouped Twitch / IGDB API credentials.
public struct IGDBCredentials: Sendable, Equatable {
    public var clientID: String
    public var clientSecret: String

    public init(clientID: String = "", clientSecret: String = "") {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }
}

/// Grouped ScreenScraper API credentials.
public struct ScreenScraperCredentials: Sendable, Equatable {
    public var devID: String
    public var devPassword: String
    public var username: String
    public var password: String

    public init(
        devID: String = "",
        devPassword: String = "",
        username: String = "",
        password: String = ""
    ) {
        self.devID = devID
        self.devPassword = devPassword
        self.username = username
        self.password = password
    }
}

/// Persistent scraper settings stored at `~/Library/Application Support/CartridgeBay/scraper_config.json` (0600).
public struct ScraperConfiguration: Sendable, Codable, Equatable {
    public var provider: ScraperProviderKind
    public var languagePreference: ScraperLanguagePreference
    public var overwriteExistingMedia: Bool
    public var overwriteExistingMetadata: Bool
    public var autoScrapeAfterImport: Bool
    public var enableMultiSourceFallback: Bool

    public var steamGridDBAPIKey: String

    public var igdbClientID: String
    public var igdbClientSecret: String

    public var screenScraperDevID: String
    public var screenScraperDevPassword: String
    public var screenScraperUsername: String
    public var screenScraperPassword: String

    public struct Credentials: Sendable, Equatable {
        public var steamGridDBAPIKey: String
        public var igdb: IGDBCredentials
        public var screenScraper: ScreenScraperCredentials

        public init(
            steamGridDBAPIKey: String = "",
            igdb: IGDBCredentials = IGDBCredentials(),
            screenScraper: ScreenScraperCredentials = ScreenScraperCredentials()
        ) {
            self.steamGridDBAPIKey = steamGridDBAPIKey
            self.igdb = igdb
            self.screenScraper = screenScraper
        }
    }

    public init(
        provider: ScraperProviderKind = .libretroThumbnails,
        languagePreference: ScraperLanguagePreference = .defaultLanguageFirst,
        overwriteExistingMedia: Bool = false,
        overwriteExistingMetadata: Bool = false,
        autoScrapeAfterImport: Bool = true,
        enableMultiSourceFallback: Bool = true,
        credentials: Credentials = Credentials()
    ) {
        self.provider = provider
        self.languagePreference = languagePreference
        self.overwriteExistingMedia = overwriteExistingMedia
        self.overwriteExistingMetadata = overwriteExistingMetadata
        self.autoScrapeAfterImport = autoScrapeAfterImport
        self.enableMultiSourceFallback = enableMultiSourceFallback
        self.steamGridDBAPIKey = credentials.steamGridDBAPIKey
        self.igdbClientID = credentials.igdb.clientID
        self.igdbClientSecret = credentials.igdb.clientSecret
        self.screenScraperDevID = credentials.screenScraper.devID
        self.screenScraperDevPassword = credentials.screenScraper.devPassword
        self.screenScraperUsername = credentials.screenScraper.username
        self.screenScraperPassword = credentials.screenScraper.password
    }

    private enum CodingKeys: String, CodingKey {
        case provider
        case languagePreference
        case overwriteExistingMedia
        case overwriteExistingMetadata
        case autoScrapeAfterImport
        case enableMultiSourceFallback
        case steamGridDBAPIKey
        case igdbClientID
        case igdbClientSecret
        case screenScraperDevID
        case screenScraperDevPassword
        case screenScraperUsername
        case screenScraperPassword
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.provider = (try? c.decode(ScraperProviderKind.self, forKey: .provider)) ?? .libretroThumbnails
        self.languagePreference = (try? c.decode(ScraperLanguagePreference.self, forKey: .languagePreference)) ?? .defaultLanguageFirst
        self.overwriteExistingMedia = (try? c.decode(Bool.self, forKey: .overwriteExistingMedia)) ?? false
        self.overwriteExistingMetadata = (try? c.decode(Bool.self, forKey: .overwriteExistingMetadata)) ?? false
        self.autoScrapeAfterImport = (try? c.decode(Bool.self, forKey: .autoScrapeAfterImport)) ?? true
        self.enableMultiSourceFallback = (try? c.decode(Bool.self, forKey: .enableMultiSourceFallback)) ?? true
        self.steamGridDBAPIKey = (try? c.decode(String.self, forKey: .steamGridDBAPIKey)) ?? ""
        self.igdbClientID = (try? c.decode(String.self, forKey: .igdbClientID)) ?? ""
        self.igdbClientSecret = (try? c.decode(String.self, forKey: .igdbClientSecret)) ?? ""
        self.screenScraperDevID = (try? c.decode(String.self, forKey: .screenScraperDevID)) ?? ""
        self.screenScraperDevPassword = (try? c.decode(String.self, forKey: .screenScraperDevPassword)) ?? ""
        self.screenScraperUsername = (try? c.decode(String.self, forKey: .screenScraperUsername)) ?? ""
        self.screenScraperPassword = (try? c.decode(String.self, forKey: .screenScraperPassword)) ?? ""
    }

    public static func defaultConfigURL(
        fileManager: FileManager = .default
    ) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("CartridgeBay", isDirectory: true)
            .appendingPathComponent("scraper_config.json", isDirectory: false)
    }

    public static func load(from url: URL = defaultConfigURL()) -> ScraperConfiguration {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ScraperConfiguration.self, from: data) else {
            return ScraperConfiguration()
        }
        return decoded
    }

    public func save(to url: URL = defaultConfigURL(), fileManager: FileManager = .default) throws {
        let parent = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: NSNumber(value: 0o600)], ofItemAtPath: url.path)
    }

    public var hasActiveCredentials: Bool {
        hasCredentials(for: provider)
    }

    public func hasCredentials(for kind: ScraperProviderKind) -> Bool {
        switch kind {
        case .libretroThumbnails:
            return true
        case .steamGridDB:
            return !steamGridDBAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .igdb:
            return !igdbClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !igdbClientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .screenScraper:
            return !screenScraperDevID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !screenScraperDevPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

public struct ScrapedArtworkURLs: Sendable, Equatable {
    public var coverURL: URL?
    public var box3DURL: URL?
    public var screenshotURL: URL?
    public var marqueeURL: URL?
    public var fanartURL: URL?

    public init(
        coverURL: URL? = nil,
        box3DURL: URL? = nil,
        screenshotURL: URL? = nil,
        marqueeURL: URL? = nil,
        fanartURL: URL? = nil
    ) {
        self.coverURL = coverURL
        self.box3DURL = box3DURL
        self.screenshotURL = screenshotURL
        self.marqueeURL = marqueeURL
        self.fanartURL = fanartURL
    }
}

public struct ScrapedDetails: Sendable, Equatable {
    public var developer: String?
    public var publisher: String?
    public var genre: String?
    public var players: String?

    public init(
        developer: String? = nil,
        publisher: String? = nil,
        genre: String? = nil,
        players: String? = nil
    ) {
        self.developer = developer
        self.publisher = publisher
        self.genre = genre
        self.players = players
    }
}

public struct ScrapedGameResult: Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var rating: Double?
    public var releaseDate: Date?
    public var developer: String?
    public var publisher: String?
    public var genre: String?
    public var players: String?
    public var artwork: ScrapedArtworkURLs

    public init(
        name: String? = nil,
        description: String? = nil,
        rating: Double? = nil,
        releaseDate: Date? = nil,
        details: ScrapedDetails = ScrapedDetails(),
        artwork: ScrapedArtworkURLs = ScrapedArtworkURLs()
    ) {
        self.name = name
        self.description = description
        self.rating = rating
        self.releaseDate = releaseDate
        self.developer = details.developer
        self.publisher = details.publisher
        self.genre = details.genre
        self.players = details.players
        self.artwork = artwork
    }
}

public enum ScraperError: Error, LocalizedError, Equatable {
    case missingCredentials(String)
    case unsupportedSystem(String)
    case notFound(String)
    case httpError(Int, String)
    case decodingError(String)
    case writeLockedByESDE

    public var errorDescription: String? {
        switch self {
        case .missingCredentials(let detail):
            return CartridgeBayL10n.fmt("error.scraper.missingCreds", "未配置刮削器凭据：%@", detail)
        case .unsupportedSystem(let system):
            return CartridgeBayL10n.fmt("error.scraper.unsupportedSystem", "当前刮削器暂不支持机种：%@", system)
        case .notFound(let title):
            return CartridgeBayL10n.fmt("error.scraper.notFound", "未找到匹配的游戏：%@", title)
        case .httpError(let code, let message):
            return CartridgeBayL10n.fmt("error.scraper.http", "刮削请求失败（HTTP %d）：%@", code, message)
        case .decodingError(let reason):
            return CartridgeBayL10n.fmt("error.scraper.decoding", "解析刮削响应失败：%@", reason)
        case .writeLockedByESDE:
            return GamelistStoreError.writeLockedByESDE.errorDescription
        }
    }
}

/// Abstracted HTTP transport so scraper providers can be fully unit-tested offline.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ScraperError.httpError(-1, CartridgeBayL10n.tr("error.http.invalidResponse", "无效的 HTTP 响应"))
        }
        return (data, httpResponse)
    }
}

public protocol MetadataScraperProvider: Sendable {
    func scrape(game: GameEntry, config: ScraperConfiguration) async throws -> ScrapedGameResult
}
