import Foundation

/// Partial metadata update applied losslessly to a `<game>` node in `gamelist.xml`.
/// Optional text fields set to `""` (or whitespace) remove the child tag; `nil` leaves it untouched.
public struct GameMetadataUpdate: Sendable, Equatable {
    public var name: String?
    public var description: String?
    public var genre: String?
    public var developer: String?
    public var publisher: String?
    public var players: String?
    public var rating: Double?
    public var clearRating: Bool
    public var releaseDate: Date?
    public var clearReleaseDate: Bool
    public var isFavorite: Bool?
    public var isHidden: Bool?
    public var playCount: Int?
    public var lastPlayed: Date?
    public var gameTimeMinutes: Int?
    public var altEmulator: String?
    public var clearAltEmulator: Bool
    public var scrapeTitle: String?

    public init(_ configure: ((inout GameMetadataUpdate) -> Void)? = nil) {
        self.name = nil
        self.description = nil
        self.genre = nil
        self.developer = nil
        self.publisher = nil
        self.players = nil
        self.rating = nil
        self.clearRating = false
        self.releaseDate = nil
        self.clearReleaseDate = false
        self.isFavorite = nil
        self.isHidden = nil
        self.playCount = nil
        self.lastPlayed = nil
        self.gameTimeMinutes = nil
        self.altEmulator = nil
        self.clearAltEmulator = false
        self.scrapeTitle = nil
        configure?(&self)
    }
}

public enum GamelistStoreError: Error, LocalizedError, Equatable {
    case writeLockedByESDE
    case invalidXML(String)

    public var errorDescription: String? {
        switch self {
        case .writeLockedByESDE:
            return "ES-DE is currently running. gamelist.xml writes are locked until ES-DE exits to prevent overwriting data."
        case .invalidXML(let reason):
            return "Invalid gamelist.xml: \(reason)"
        }
    }
}

/// Lossless reader and incremental writer for ES-DE `gamelist.xml` files using `XMLDocument`.
public enum GamelistStore {
    /// Normalizes a gamelist path by converting backslashes to `/` and stripping leading `./`.
    public static func normalizeGamelistPath(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        while value.hasPrefix("./") {
            value = String(value.dropFirst(2))
        }
        return value
    }

    /// Reads `<game>` records keyed by normalized relative path. Returns `[:]` if the file does not exist.
    public static func readRecords(from url: URL) throws -> [String: GamelistRecord] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return [:]
        }
        let data = try Data(contentsOf: url)
        return try parseRecords(from: data)
    }

    public static func parseRecords(from data: Data) throws -> [String: GamelistRecord] {
        let document: XMLDocument
        do {
            document = try XMLDocument(data: data, options: [])
        } catch {
            throw GamelistStoreError.invalidXML(error.localizedDescription)
        }
        guard let root = document.rootElement() else {
            throw GamelistStoreError.invalidXML("Missing root element")
        }

        var records: [String: GamelistRecord] = [:]
        for gameEl in root.elements(forName: "game") {
            guard let rawPath = gameEl.elements(forName: "path").first?.stringValue else {
                continue
            }
            let normalized = normalizeGamelistPath(rawPath)
            guard !normalized.isEmpty else { continue }

            let ratingValue = childString(gameEl, "rating").flatMap { Double($0) }
            let releaseDate = childString(gameEl, "releasedate").flatMap { GamelistDateFormatter.parse($0) }
            let lastPlayed = childString(gameEl, "lastplayed").flatMap { GamelistDateFormatter.parse($0) }
            let playCount = childString(gameEl, "playcount").flatMap { Int($0) } ?? 0
            let gameTime = childString(gameEl, "gametime").flatMap { Int($0) } ?? 0
            let isFavorite = parseBool(childString(gameEl, "favorite"))
            let isHidden = parseBool(childString(gameEl, "hidden"))

            let record = GamelistRecord(normalizedPath: normalized) { item in
                item.name = childString(gameEl, "name")
                item.description = childString(gameEl, "desc")
                item.rating = ratingValue
                item.releaseDate = releaseDate
                item.developer = childString(gameEl, "developer")
                item.publisher = childString(gameEl, "publisher")
                item.genre = childString(gameEl, "genre")
                item.players = childString(gameEl, "players")
                item.isFavorite = isFavorite
                item.isHidden = isHidden
                item.playCount = playCount
                item.lastPlayed = lastPlayed
                item.gameTimeMinutes = gameTime
                item.altEmulator = childString(gameEl, "altemulator")
                item.scrapeTitle = childString(gameEl, "cartridgebay_scrapetitle")
                    ?? childString(gameEl, "retromac_scrapetitle")
            }
            records[normalized] = record
        }

        return records
    }

    /// Applies `update` to a single `<game>` node in `url`, preserving all untouched nodes and tags verbatim.
    /// Writes atomically after checking the ES-DE write lock.
    public static func applyUpdate(
        _ update: GameMetadataUpdate,
        forNormalizedPath relativePath: String,
        defaultName: String,
        in url: URL,
        isWriteLocked: Bool
    ) throws {
        if isWriteLocked {
            throw GamelistStoreError.writeLockedByESDE
        }

        let normalizedTarget = normalizeGamelistPath(relativePath)
        let fileManager = FileManager.default
        let document: XMLDocument

        if fileManager.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            do {
                document = try XMLDocument(data: data, options: [.nodePreserveAll])
            } catch {
                throw GamelistStoreError.invalidXML(error.localizedDescription)
            }
        } else {
            let root = XMLElement(name: "gameList")
            document = XMLDocument(rootElement: root)
            document.version = "1.0"
            document.characterEncoding = "UTF-8"
        }

        let root: XMLElement
        if let existingRoot = document.rootElement() {
            root = existingRoot
        } else {
            let created = XMLElement(name: "gameList")
            document.setRootElement(created)
            root = created
        }

        let gameEl: XMLElement
        if let existing = root.elements(forName: "game").first(where: { el in
            guard let raw = el.elements(forName: "path").first?.stringValue else { return false }
            return normalizeGamelistPath(raw) == normalizedTarget
        }) {
            gameEl = existing
        } else {
            let created = XMLElement(name: "game")
            created.addChild(XMLElement(name: "path", stringValue: "./\(normalizedTarget)"))
            created.addChild(XMLElement(name: "name", stringValue: defaultName))
            root.addChild(created)
            gameEl = created
        }

        if let name = update.name {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                setChild(gameEl, tag: "name", value: trimmed)
            }
        }
        applyOptionalText(gameEl, tag: "desc", value: update.description)
        applyOptionalText(gameEl, tag: "genre", value: update.genre)
        applyOptionalText(gameEl, tag: "developer", value: update.developer)
        applyOptionalText(gameEl, tag: "publisher", value: update.publisher)
        applyOptionalText(gameEl, tag: "players", value: update.players)
        if update.clearRating {
            removeChild(gameEl, tag: "rating")
        } else if let rating = update.rating {
            let clamped = min(1.0, max(0.0, rating))
            setChild(gameEl, tag: "rating", value: String(format: "%.2f", clamped))
        }
        if update.clearReleaseDate {
            removeChild(gameEl, tag: "releasedate")
        } else if let releaseDate = update.releaseDate {
            setChild(gameEl, tag: "releasedate", value: GamelistDateFormatter.format(releaseDate))
        }
        if let isFavorite = update.isFavorite {
            setChild(gameEl, tag: "favorite", value: isFavorite ? "true" : "false")
        }
        if let isHidden = update.isHidden {
            setChild(gameEl, tag: "hidden", value: isHidden ? "true" : "false")
        }
        if let playCount = update.playCount {
            setChild(gameEl, tag: "playcount", value: String(max(0, playCount)))
        }
        if let lastPlayed = update.lastPlayed {
            setChild(gameEl, tag: "lastplayed", value: GamelistDateFormatter.format(lastPlayed))
        }
        if let gameTimeMinutes = update.gameTimeMinutes {
            setChild(gameEl, tag: "gametime", value: String(max(0, gameTimeMinutes)))
        }
        if update.clearAltEmulator {
            removeChild(gameEl, tag: "altemulator")
        } else if let altEmulator = update.altEmulator {
            setChild(gameEl, tag: "altemulator", value: altEmulator)
        }
        applyOptionalText(gameEl, tag: "cartridgebay_scrapetitle", value: update.scrapeTitle)

        let parentDir = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let outputData = document.xmlData(options: [.nodePrettyPrint])
        try outputData.write(to: url, options: .atomic)
    }

    /// Removes the `<game>` node matching `relativePath` from `url` while preserving all other nodes verbatim.
    public static func removeGame(
        forNormalizedPath relativePath: String,
        in url: URL,
        isWriteLocked: Bool
    ) throws {
        if isWriteLocked {
            throw GamelistStoreError.writeLockedByESDE
        }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            return
        }

        let normalizedTarget = normalizeGamelistPath(relativePath)
        let data = try Data(contentsOf: url)
        let document: XMLDocument
        do {
            document = try XMLDocument(data: data, options: [.nodePreserveAll])
        } catch {
            throw GamelistStoreError.invalidXML(error.localizedDescription)
        }

        guard let root = document.rootElement() else {
            return
        }

        var removedAny = false
        for gameEl in root.elements(forName: "game") {
            guard let raw = gameEl.elements(forName: "path").first?.stringValue else { continue }
            if normalizeGamelistPath(raw) == normalizedTarget {
                gameEl.detach()
                removedAny = true
            }
        }

        guard removedAny else { return }
        let outputData = document.xmlData(options: [.nodePrettyPrint])
        try outputData.write(to: url, options: .atomic)
    }

    private static func childString(_ element: XMLElement, _ tag: String) -> String? {
        guard let raw = element.elements(forName: tag).first?.stringValue else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseBool(_ value: String?) -> Bool {
        guard let value else { return false }
        switch value.lowercased() {
        case "true", "1", "yes":
            return true
        default:
            return false
        }
    }

    private static func setChild(_ element: XMLElement, tag: String, value: String) {
        if let existing = element.elements(forName: tag).first {
            existing.stringValue = value
        } else {
            element.addChild(XMLElement(name: tag, stringValue: value))
        }
    }

    private static func applyOptionalText(_ element: XMLElement, tag: String, value: String?) {
        guard let value else { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            removeChild(element, tag: tag)
        } else {
            setChild(element, tag: tag, value: trimmed)
        }
    }

    private static func removeChild(_ element: XMLElement, tag: String) {
        for existing in element.elements(forName: tag) {
            existing.detach()
        }
    }
}
