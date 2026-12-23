import Foundation

/// Scans ES-DE ROM directories and merges `gamelist.xml` metadata and `downloaded_media`.
public enum ROMScanner {
    /// Scans all systems whose ROM directories exist and returns discovered games sorted by name.
    public static func scanLibrary(
        paths: ESDEPaths,
        systems: [GameSystem],
        fileManager: FileManager = .default
    ) -> [GameEntry] {
        var allGames: [GameEntry] = []

        for system in systems {
            let scanned = scanSystem(system, paths: paths, fileManager: fileManager)
            allGames.append(contentsOf: scanned)
        }

        return allGames.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public static func scanSystem(
        _ system: GameSystem,
        paths: ESDEPaths,
        fileManager: FileManager = .default
    ) -> [GameEntry] {
        let romRoot = system.romDirectory.standardizedFileURL
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: romRoot.path, isDirectory: &isDir), isDir.boolValue else {
            return []
        }

        let gamelistURL = paths.gamelistURL(for: system.name)
        let records = (try? GamelistStore.readRecords(from: gamelistURL)) ?? [:]

        let resourceKeys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isHiddenKey]
        guard let enumerator = fileManager.enumerator(
            at: romRoot,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        let rootComponents = romRoot.pathComponents
        var matchedFiles: [URL] = []

        for case let itemURL as URL in enumerator {
            guard let values = try? itemURL.resourceValues(forKeys: Set(resourceKeys)) else {
                continue
            }
            if values.isHidden == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            if values.isDirectory == true {
                let folderName = itemURL.lastPathComponent.lowercased()
                if folderName == "media" || folderName == "downloaded_media" {
                    enumerator.skipDescendants()
                }
                continue
            }

            let isLaunchableFile: Bool
            if values.isRegularFile == true {
                isLaunchableFile = true
            } else if values.isSymbolicLink == true {
                var targetIsDir: ObjCBool = false
                isLaunchableFile = fileManager.fileExists(atPath: itemURL.path, isDirectory: &targetIsDir) && !targetIsDir.boolValue
            } else {
                isLaunchableFile = false
            }
            guard isLaunchableFile else { continue }

            let ext = ".\(itemURL.pathExtension.lowercased())"
            guard system.extensions.contains(ext) else { continue }

            matchedFiles.append(itemURL.standardizedFileURL)
        }

        // Hide companion files referenced by .m3u / .cue playlists so multi-track/multi-disc games appear once.
        let hiddenCompanionPaths = collectReferencedCompanionPaths(from: matchedFiles)
        var results: [GameEntry] = []

        for stdURL in matchedFiles {
            if hiddenCompanionPaths.contains(stdURL.path) {
                continue
            }
            let relativePath = computeRelativePath(from: rootComponents, to: stdURL.pathComponents)
            guard !relativePath.isEmpty else { continue }

            let defaultName = stdURL.deletingPathExtension().lastPathComponent
            let media = MediaResolver.resolveMedia(
                mediaDirectory: paths.mediaDirectory,
                systemName: system.name,
                relativePath: relativePath
            ) { candidatePath in
                fileManager.fileExists(atPath: candidatePath)
            }

            var entry = GameEntry(
                systemName: system.name,
                romURL: stdURL,
                relativePath: relativePath,
                name: defaultName,
                media: media
            )
            if let record = records[entry.relativePath] {
                entry.apply(record: record)
            }
            results.append(entry)
        }

        return results
    }

    private static func collectReferencedCompanionPaths(from files: [URL]) -> Set<String> {
        var hidden: Set<String> = []
        let presentPaths = Set(files.map(\.path))

        for file in files where file.pathExtension.lowercased() == "m3u" {
            for ref in ROMImportClassifier.parseM3UReferences(fileURL: file) {
                let refPath = ref.standardizedFileURL.path
                guard refPath != file.path, presentPaths.contains(refPath) else { continue }
                hidden.insert(refPath)
                if ref.pathExtension.lowercased() == "cue" {
                    for subRef in ROMImportClassifier.parseCueReferences(fileURL: ref) {
                        let subPath = subRef.standardizedFileURL.path
                        if subPath != file.path && presentPaths.contains(subPath) {
                            hidden.insert(subPath)
                        }
                    }
                }
            }
        }

        for file in files where file.pathExtension.lowercased() == "cue" {
            for ref in ROMImportClassifier.parseCueReferences(fileURL: file) {
                let refPath = ref.standardizedFileURL.path
                if refPath != file.path && presentPaths.contains(refPath) {
                    hidden.insert(refPath)
                }
            }
        }

        return hidden
    }

    /// Re-reads `gamelist.xml` for every system represented in `games` without re-walking ROM folders.
    public static func reloadMetadata(for games: [GameEntry], paths: ESDEPaths) -> [GameEntry] {
        let systemNames = Set(games.map(\.systemName))
        var recordsBySystem: [String: [String: GamelistRecord]] = [:]
        for systemName in systemNames {
            let url = paths.gamelistURL(for: systemName)
            recordsBySystem[systemName] = (try? GamelistStore.readRecords(from: url)) ?? [:]
        }

        return games.map { game in
            var updated = game
            if let record = recordsBySystem[game.systemName]?[game.relativePath] {
                updated.apply(record: record)
            } else {
                // Reset mutable gamelist fields if the entry was removed externally by ES-DE.
                updated.isFavorite = false
                updated.isHidden = false
                updated.playCount = 0
                updated.lastPlayed = nil
                updated.gameTimeMinutes = 0
                updated.altEmulator = nil
                updated.name = game.romURL.deletingPathExtension().lastPathComponent
            }
            return updated
        }
    }

    private static func computeRelativePath(from rootComponents: [String], to targetComponents: [String]) -> String {
        guard targetComponents.count > rootComponents.count else {
            return ""
        }
        guard Array(targetComponents.prefix(rootComponents.count)) == rootComponents else {
            return ""
        }
        let remainder = targetComponents.dropFirst(rootComponents.count)
        return GamelistStore.normalizeGamelistPath(remainder.joined(separator: "/"))
    }
}
