import Foundation

public struct GameDeletionOutcome: Sendable, Equatable {
    public var deletedGameIDs: [String]
    public var trashedROMFilesCount: Int
    public var trashedMediaFilesCount: Int
    public var failures: [String]

    public init(
        deletedGameIDs: [String] = [],
        trashedROMFilesCount: Int = 0,
        trashedMediaFilesCount: Int = 0,
        failures: [String] = []
    ) {
        self.deletedGameIDs = deletedGameIDs
        self.trashedROMFilesCount = trashedROMFilesCount
        self.trashedMediaFilesCount = trashedMediaFilesCount
        self.failures = failures
    }
}

/// Safely moves game ROMs (including `.cue`/`.m3u` companion tracks) and optional scraped media
/// into the macOS Trash, and losslessly removes their `<game>` entries from `gamelist.xml`.
public struct GameDeletionService: @unchecked Sendable {
    public typealias TrashHandler = (URL) throws -> Void

    private let fileManager: FileManager
    private let trashHandler: TrashHandler

    public init(
        fileManager: FileManager = .default,
        trashHandler: TrashHandler? = nil
    ) {
        self.fileManager = fileManager
        if let trashHandler {
            self.trashHandler = trashHandler
        } else {
            self.trashHandler = { url in
                try fileManager.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }

    /// Resolves the ROM file, any `.cue`/`.m3u` companion tracks, and optional media files to trash.
    public func collectFilesToTrash(
        for game: GameEntry,
        includeMedia: Bool
    ) -> (romFiles: [URL], mediaFiles: [URL]) {
        var romFiles: [URL] = []
        var seenROMPaths: Set<String> = []

        func appendROMIfPresent(_ url: URL) {
            let std = url.standardizedFileURL
            guard fileManager.fileExists(atPath: std.path),
                  seenROMPaths.insert(std.path).inserted else {
                return
            }
            romFiles.append(std)
        }

        // Collect companion tracks BEFORE trashing the manifest file
        let ext = game.romURL.pathExtension.lowercased()
        let parentDir = game.romURL.deletingLastPathComponent()
        if ext == "cue" {
            for filename in parseCueReferencedFiles(at: game.romURL) {
                appendROMIfPresent(parentDir.appendingPathComponent(filename))
            }
        } else if ext == "m3u" {
            for relative in parseM3UReferencedFiles(at: game.romURL) {
                let discURL = parentDir.appendingPathComponent(relative)
                if discURL.pathExtension.lowercased() == "cue" {
                    for cueTrack in parseCueReferencedFiles(at: discURL) {
                        appendROMIfPresent(discURL.deletingLastPathComponent().appendingPathComponent(cueTrack))
                    }
                }
                appendROMIfPresent(discURL)
            }
        }
        appendROMIfPresent(game.romURL)

        var mediaFiles: [URL] = []
        if includeMedia {
            let candidates = [
                game.media.coverURL,
                game.media.box3DURL,
                game.media.miximageURL,
                game.media.screenshotURL,
                game.media.titleScreenURL,
                game.media.marqueeURL,
                game.media.fanartURL
            ].compactMap { $0?.standardizedFileURL }

            var seenMedia: Set<String> = []
            for mediaURL in candidates {
                if fileManager.fileExists(atPath: mediaURL.path),
                   seenMedia.insert(mediaURL.path).inserted {
                    mediaFiles.append(mediaURL)
                }
            }
        }

        return (romFiles, mediaFiles)
    }

    public func deleteGames(
        _ games: [GameEntry],
        paths: ESDEPaths,
        includeMedia: Bool,
        isWriteLocked: Bool
    ) throws -> GameDeletionOutcome {
        if isWriteLocked {
            throw GamelistStoreError.writeLockedByESDE
        }

        var outcome = GameDeletionOutcome()

        for game in games {
            let collected = collectFilesToTrash(for: game, includeMedia: includeMedia)
            var gameFailed = false

            for romURL in collected.romFiles {
                do {
                    try trashHandler(romURL)
                    outcome.trashedROMFilesCount += 1
                } catch {
                    outcome.failures.append("\(game.name) (\(romURL.lastPathComponent))：\(error.localizedDescription)")
                    gameFailed = true
                }
            }

            if !gameFailed {
                for mediaURL in collected.mediaFiles {
                    do {
                        try trashHandler(mediaURL)
                        outcome.trashedMediaFilesCount += 1
                    } catch {
                        // Media trash failure should not block gamelist cleanup; report as warning
                        outcome.failures.append("\(game.name) (\(mediaURL.lastPathComponent))：\(error.localizedDescription)")
                    }
                }

                do {
                    let gamelistURL = paths.gamelistURL(for: game.systemName)
                    try GamelistStore.removeGame(
                        forNormalizedPath: game.relativePath,
                        in: gamelistURL,
                        isWriteLocked: isWriteLocked
                    )
                    outcome.deletedGameIDs.append(game.id)
                } catch {
                    outcome.failures.append("\(game.name) (gamelist.xml)：\(error.localizedDescription)")
                }
            }
        }

        return outcome
    }

    // MARK: - Cue / M3U Manifest Helpers

    private func parseCueReferencedFiles(at cueURL: URL) -> [String] {
        guard let content = (try? String(contentsOf: cueURL, encoding: .utf8))
            ?? (try? String(contentsOf: cueURL, encoding: .isoLatin1)) else {
            return []
        }
        var files: [String] = []
        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.uppercased().hasPrefix("FILE ") else { continue }
            if let firstQuote = line.firstIndex(of: "\""),
               let lastQuote = line[line.index(after: firstQuote)...].firstIndex(of: "\"") {
                let name = String(line[line.index(after: firstQuote)..<lastQuote])
                if !name.isEmpty {
                    files.append(name)
                }
            } else {
                let parts = line.split(separator: " ")
                if parts.count >= 2 {
                    files.append(String(parts[1]))
                }
            }
        }
        return files
    }

    private func parseM3UReferencedFiles(at m3uURL: URL) -> [String] {
        guard let content = (try? String(contentsOf: m3uURL, encoding: .utf8))
            ?? (try? String(contentsOf: m3uURL, encoding: .isoLatin1)) else {
            return []
        }
        return content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }
}
