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

    public init(
        normalizedPath: String,
        name: String? = nil,
        description: String? = nil,
        rating: Double? = nil,
        releaseDate: Date? = nil,
        developer: String? = nil,
        publisher: String? = nil,
        genre: String? = nil,
        players: String? = nil,
        isFavorite: Bool = false,
        isHidden: Bool = false,
        playCount: Int = 0,
        lastPlayed: Date? = nil,
        gameTimeMinutes: Int = 0,
        altEmulator: String? = nil
    ) {
        self.normalizedPath = normalizedPath
        self.name = name
        self.description = description
        self.rating = rating
        self.releaseDate = releaseDate
        self.developer = developer
        self.publisher = publisher
        self.genre = genre
        self.players = players
        self.isFavorite = isFavorite
        self.isHidden = isHidden
        self.playCount = playCount
        self.lastPlayed = lastPlayed
        self.gameTimeMinutes = gameTimeMinutes
        self.altEmulator = altEmulator
    }
}

/// Unified game entry presented in the RetroMac library UI.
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
    public var media: GameMedia

    public init(
        systemName: String,
        romURL: URL,
        relativePath: String,
        name: String,
        description: String? = nil,
        rating: Double? = nil,
        releaseDate: Date? = nil,
        developer: String? = nil,
        publisher: String? = nil,
        genre: String? = nil,
        players: String? = nil,
        isFavorite: Bool = false,
        isHidden: Bool = false,
        playCount: Int = 0,
        lastPlayed: Date? = nil,
        gameTimeMinutes: Int = 0,
        altEmulator: String? = nil,
        media: GameMedia = GameMedia()
    ) {
        self.systemName = systemName
        self.romURL = romURL.standardizedFileURL
        self.relativePath = GamelistStore.normalizeGamelistPath(relativePath)
        self.name = name
        self.description = description
        self.rating = rating
        self.releaseDate = releaseDate
        self.developer = developer
        self.publisher = publisher
        self.genre = genre
        self.players = players
        self.isFavorite = isFavorite
        self.isHidden = isHidden
        self.playCount = playCount
        self.lastPlayed = lastPlayed
        self.gameTimeMinutes = gameTimeMinutes
        self.altEmulator = altEmulator
        self.media = media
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
    }
}
