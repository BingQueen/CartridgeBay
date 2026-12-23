import Foundation

/// Resolved media URLs from ES-DE's `downloaded_media/<system>/` layout.
public struct GameMedia: Sendable, Hashable {
    public var coverURL: URL?
    public var box3DURL: URL?
    public var miximageURL: URL?
    public var screenshotURL: URL?
    public var titleScreenURL: URL?
    public var marqueeURL: URL?
    public var fanartURL: URL?

    public init(
        coverURL: URL? = nil,
        box3DURL: URL? = nil,
        miximageURL: URL? = nil,
        screenshotURL: URL? = nil,
        titleScreenURL: URL? = nil,
        marqueeURL: URL? = nil,
        fanartURL: URL? = nil
    ) {
        self.coverURL = coverURL
        self.box3DURL = box3DURL
        self.miximageURL = miximageURL
        self.screenshotURL = screenshotURL
        self.titleScreenURL = titleScreenURL
        self.marqueeURL = marqueeURL
        self.fanartURL = fanartURL
    }

    /// Best image to render on the cover wall.
    public var primaryCoverURL: URL? {
        coverURL ?? box3DURL ?? miximageURL ?? screenshotURL ?? titleScreenURL
    }

    /// Best image to show as a wide preview banner in the inspector.
    public var previewURL: URL? {
        screenshotURL ?? fanartURL ?? titleScreenURL ?? miximageURL ?? coverURL ?? box3DURL
    }
}

/// Raw metadata record read from a `<game>` node inside `gamelist.xml`.
public struct GamelistRecord: Sendable, Equatable {
    public var normalizedPath: String
    public var name: String?
    public var description: String?
    public var rating: Double?
    public var releaseDate: Date?
    public var developer: String?
    public var publisher: String?
    public var genre: String?
    public var players: String?
    public var isFavorite: Bool
    public var isHidden: Bool
    public var playCount: Int
    public var lastPlayed: Date?
    public var gameTimeMinutes: Int
    public var altEmulator: String?
    /// Canonical/original game title used for metadata & artwork scraping, decoupled from the local display `name`.
    public var scrapeTitle: String?

    public init(
        normalizedPath: String,
        configure: ((inout GamelistRecord) -> Void)? = nil
    ) {
        self.normalizedPath = normalizedPath
        self.name = nil
        self.description = nil
        self.rating = nil
        self.releaseDate = nil
        self.developer = nil
        self.publisher = nil
        self.genre = nil
        self.players = nil
        self.isFavorite = false
        self.isHidden = false
        self.playCount = 0
        self.lastPlayed = nil
        self.gameTimeMinutes = 0
        self.altEmulator = nil
        self.scrapeTitle = nil
        configure?(&self)
    }
}

/// Unified game entry presented in the CartridgeBay library UI.
public struct GameEntry: Sendable, Hashable, Identifiable {
    public var id: String { "\(systemName)/\(relativePath)" }
    public let systemName: String
    public let romURL: URL
    /// Path relative to the system's ROM directory, without leading `./` and using `/`.
    public let relativePath: String
    public var gamelistPath: String { "./\(relativePath)" }

    public var name: String
    public var description: String?
    public var rating: Double?
    public var releaseDate: Date?
    public var developer: String?
    public var publisher: String?
    public var genre: String?
    public var players: String?
    public var isFavorite: Bool
    public var isHidden: Bool
    public var playCount: Int
    public var lastPlayed: Date?
    public var gameTimeMinutes: Int
    public var altEmulator: String?
    /// Canonical/original game title used for scraping, decoupled from the user's local display `name`.
    public var scrapeTitle: String?
    public var media: GameMedia

    public init(
        systemName: String,
        romURL: URL,
        relativePath: String,
        name: String,
        media: GameMedia = GameMedia(),
        configure: ((inout GameEntry) -> Void)? = nil
    ) {
        self.systemName = systemName
        self.romURL = romURL.standardizedFileURL
        self.relativePath = GamelistStore.normalizeGamelistPath(relativePath)
        self.name = name
        self.description = nil
        self.rating = nil
        self.releaseDate = nil
        self.developer = nil
        self.publisher = nil
        self.genre = nil
        self.players = nil
        self.isFavorite = false
        self.isHidden = false
        self.playCount = 0
        self.lastPlayed = nil
        self.gameTimeMinutes = 0
        self.altEmulator = nil
        self.scrapeTitle = nil
        self.media = media
        configure?(&self)
    }

    /// Applies values from a parsed `GamelistRecord`, keeping existing filename/URL identity.
    public mutating func apply(record: GamelistRecord) {
        if let recordName = record.name, !recordName.isEmpty {
            name = recordName
        }
        description = record.description
        rating = record.rating
        releaseDate = record.releaseDate
        developer = record.developer
        publisher = record.publisher
        genre = record.genre
        players = record.players
        isFavorite = record.isFavorite
        isHidden = record.isHidden
        playCount = record.playCount
        lastPlayed = record.lastPlayed
        gameTimeMinutes = record.gameTimeMinutes
        altEmulator = record.altEmulator
        scrapeTitle = record.scrapeTitle
    }
}
