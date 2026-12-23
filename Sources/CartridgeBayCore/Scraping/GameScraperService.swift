import Foundation

/// Orchestrates scraping a game's metadata + artwork and persisting both to ES-DE locations.
public struct GameScraperService {
    private let transport: HTTPTransport
    private let fileManager: FileManager
    private let datMatcher: LibretroDATMatcher

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        fileManager: FileManager = .default,
        datMatcher: LibretroDATMatcher? = nil
    ) {
        self.transport = transport
        self.fileManager = fileManager
        self.datMatcher = datMatcher ?? LibretroDATMatcher(transport: transport, fileManager: fileManager)
    }

    public func makeProvider(for kind: ScraperProviderKind) -> MetadataScraperProvider {
        switch kind {
        case .libretroThumbnails:
            return LibretroThumbnailScraperProvider(transport: transport, datMatcher: datMatcher)
        case .steamGridDB:
            return SteamGridDBScraperProvider(transport: transport)
        case .igdb:
            return IGDBScraperProvider(transport: transport)
        case .screenScraper:
            return ScreenScraperProvider(transport: transport)
        }
    }

    /// Scrapes `game`, saves artwork under `paths.mediaDirectory`, updates `gamelist.xml` losslessly,
    /// and returns the refreshed `GameEntry`.
    public func scrapeAndSave(
        game: GameEntry,
        paths: ESDEPaths,
        config: ScraperConfiguration,
        writeLockState: WriteLockState,
        providerOverride: MetadataScraperProvider? = nil
    ) async throws -> GameEntry {
        guard !writeLockState.isESDERunning else {
            throw ScraperError.writeLockedByESDE
        }

        // Resolve canonical No-Intro / Redump title via CRC32 DAT lookup when scrapeTitle is unset.
        var workingGame = game
        let hadExplicitScrapeTitle = !(game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        var resolvedDATTitle: String?
        if !hadExplicitScrapeTitle && fileManager.fileExists(atPath: game.romURL.path) {
            if let canonical = await datMatcher.lookupCanonicalTitle(for: game), !canonical.isEmpty {
                workingGame.scrapeTitle = canonical
                resolvedDATTitle = canonical
            }
        }

        let scraped = try await scrapeWithCascade(
            game: workingGame,
            config: config,
            providerOverride: providerOverride
        )

        guard !writeLockState.isESDERunning else {
            throw ScraperError.writeLockedByESDE
        }

        // Download artwork assets into ES-DE's canonical folders.
        let artworkPairs: [(URL?, MediaKind)] = [
            (scraped.artwork.coverURL, .covers),
            (scraped.artwork.box3DURL, .box3D),
            (scraped.artwork.screenshotURL, .screenshots),
            (scraped.artwork.marqueeURL, .marquees),
            (scraped.artwork.fanartURL, .fanart)
        ]

        var updatedMedia = game.media
        for (remoteURL, kind) in artworkPairs {
            guard let remoteURL else { continue }
            if !config.overwriteExistingMedia && hasExistingMedia(in: updatedMedia, kind: kind) {
                continue
            }
            guard let (imageData, ext) = await downloadImage(from: remoteURL) else {
                continue
            }
            let target = MediaSaveTarget(
                mediaDirectory: paths.mediaDirectory,
                systemName: game.systemName,
                relativePath: game.relativePath,
                kind: kind,
                fileExtension: ext
            )
            let savedURL = try? MediaResolver.saveMediaData(
                imageData,
                to: target,
                overwrite: config.overwriteExistingMedia,
                fileManager: fileManager
            )
            if let savedURL {
                assignMediaURL(savedURL, to: &updatedMedia, kind: kind)
            }
        }

        // Build lossless metadata update respecting overwriteExistingMetadata and decoupled scrapeTitle.
        let defaultStem = game.romURL.deletingPathExtension().lastPathComponent
        let hasCustomName = !game.name.isEmpty && game.name != defaultStem
        let hasLocalizedLocalName = game.name.unicodeScalars.contains { !$0.isASCII }

        var update = GameMetadataUpdate()
        if let resolvedDATTitle {
            update.scrapeTitle = resolvedDATTitle
        }
        // When the user explicitly decoupled `scrapeTitle` from the display `name`, preserve `name`.
        // Also preserve localized display names (e.g. Chinese ROM names) unless overwriteExistingMetadata is on.
        let shouldPreserveDisplayName = hadExplicitScrapeTitle || (!config.overwriteExistingMetadata && (hasCustomName || (resolvedDATTitle != nil && hasLocalizedLocalName)))
        if let scrapedName = scraped.name, !scrapedName.isEmpty, !shouldPreserveDisplayName {
            update.name = scrapedName
        }
        if let desc = scraped.description, !desc.isEmpty,
           (config.overwriteExistingMetadata || (game.description?.isEmpty ?? true)) {
            update.description = desc
        }
        if let genre = scraped.genre, !genre.isEmpty,
           (config.overwriteExistingMetadata || (game.genre?.isEmpty ?? true)) {
            update.genre = genre
        }
        if let developer = scraped.developer, !developer.isEmpty,
           (config.overwriteExistingMetadata || (game.developer?.isEmpty ?? true)) {
            update.developer = developer
        }
        if let publisher = scraped.publisher, !publisher.isEmpty,
           (config.overwriteExistingMetadata || (game.publisher?.isEmpty ?? true)) {
            update.publisher = publisher
        }
        if let players = scraped.players, !players.isEmpty,
           (config.overwriteExistingMetadata || (game.players?.isEmpty ?? true)) {
            update.players = players
        }
        if let rating = scraped.rating,
           (config.overwriteExistingMetadata || game.rating == nil) {
            update.rating = rating
        }
        if let releaseDate = scraped.releaseDate,
           (config.overwriteExistingMetadata || game.releaseDate == nil) {
            update.releaseDate = releaseDate
        }

        let gamelistURL = paths.gamelistURL(for: game.systemName)
        try GamelistStore.applyUpdate(
            update,
            forNormalizedPath: game.relativePath,
            defaultName: game.name,
            in: gamelistURL,
            isWriteLocked: writeLockState.isESDERunning
        )

        var updatedGame = game
        updatedGame.media = updatedMedia
        if let name = update.name { updatedGame.name = name }
        if let scrapeTitle = update.scrapeTitle { updatedGame.scrapeTitle = scrapeTitle }
        if let desc = update.description { updatedGame.description = desc }
        if let genre = update.genre { updatedGame.genre = genre }
        if let developer = update.developer { updatedGame.developer = developer }
        if let publisher = update.publisher { updatedGame.publisher = publisher }
        if let players = update.players { updatedGame.players = players }
        if let rating = update.rating { updatedGame.rating = rating }
        if let releaseDate = update.releaseDate { updatedGame.releaseDate = releaseDate }
        return updatedGame
    }

    private func scrapeWithCascade(
        game: GameEntry,
        config: ScraperConfiguration,
        providerOverride: MetadataScraperProvider?
    ) async throws -> ScrapedGameResult {
        if let providerOverride {
            return try await providerOverride.scrape(game: game, config: config)
        }

        var orderedKinds: [ScraperProviderKind] = [config.provider]
        if config.enableMultiSourceFallback {
            let fallbackOrder: [ScraperProviderKind] = [.libretroThumbnails, .steamGridDB, .igdb, .screenScraper]
            for kind in fallbackOrder where kind != config.provider && config.hasCredentials(for: kind) {
                orderedKinds.append(kind)
            }
        }

        var lastError: Error?
        for kind in orderedKinds {
            let provider = makeProvider(for: kind)
            do {
                return try await provider.scrape(game: game, config: config)
            } catch let error as ScraperError {
                switch error {
                case .notFound, .unsupportedSystem, .httpError:
                    lastError = error
                    continue
                default:
                    throw error
                }
            } catch {
                lastError = error
                continue
            }
        }

        throw lastError ?? ScraperError.notFound(game.scrapeTitle ?? game.name)
    }

    private func downloadImage(from url: URL) async -> (Data, String)? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        guard let (data, response) = try? await transport.send(request),
              (200...299).contains(response.statusCode),
              !data.isEmpty else {
            return nil
        }

        let mime = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let pathExt = url.pathExtension.lowercased()
        let ext: String
        if mime.contains("png") || pathExt == "png" {
            ext = ".png"
        } else if mime.contains("webp") || pathExt == "webp" {
            ext = ".webp"
        } else {
            ext = ".jpg"
        }
        return (data, ext)
    }

    private func hasExistingMedia(in media: GameMedia, kind: MediaKind) -> Bool {
        switch kind {
        case .covers: return media.coverURL != nil
        case .box3D: return media.box3DURL != nil
        case .miximages: return media.miximageURL != nil
        case .screenshots: return media.screenshotURL != nil
        case .titlescreens: return media.titleScreenURL != nil
        case .marquees: return media.marqueeURL != nil
        case .fanart: return media.fanartURL != nil
        }
    }

    private func assignMediaURL(_ url: URL, to media: inout GameMedia, kind: MediaKind) {
        switch kind {
        case .covers: media.coverURL = url
        case .box3D: media.box3DURL = url
        case .miximages: media.miximageURL = url
        case .screenshots: media.screenshotURL = url
        case .titlescreens: media.titleScreenURL = url
        case .marquees: media.marqueeURL = url
        case .fanart: media.fanartURL = url
        }
    }
}
