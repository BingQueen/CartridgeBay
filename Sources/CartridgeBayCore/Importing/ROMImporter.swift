import Foundation

public enum ROMImportMode: String, Sendable, CaseIterable, Identifiable {
    case copy
    case move

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .copy:
            return CartridgeBayL10n.tr("import.mode.copy", "复制文件（保留源文件）")
        case .move:
            return CartridgeBayL10n.tr("import.mode.move", "移动文件")
        }
    }
}

public enum ROMCollisionPolicy: String, Sendable, CaseIterable, Identifiable {
    case skip
    case overwrite

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .skip:
            return CartridgeBayL10n.tr("import.collision.skip", "跳过同名文件")
        case .overwrite:
            return CartridgeBayL10n.tr("import.collision.overwrite", "覆盖同名文件")
        }
    }
}

public struct ImportFailure: Sendable, Equatable {
    public let fileName: String
    public let reason: String

    public init(fileName: String, reason: String) {
        self.fileName = fileName
        self.reason = reason
    }
}

public struct ROMImportResult: Sendable, Equatable {
    public var importedCount: Int
    public var skippedCount: Int
    public var failedItems: [ImportFailure]

    public init(importedCount: Int = 0, skippedCount: Int = 0, failedItems: [ImportFailure] = []) {
        self.importedCount = importedCount
        self.skippedCount = skippedCount
        self.failedItems = failedItems
    }
}

/// Copies or moves classified `ImportItem` bundles into the matching ES-DE system ROM folders.
public enum ROMImporter {
    public static func importItems(
        _ items: [ImportItem],
        systems: [GameSystem],
        mode: ROMImportMode = .copy,
        collisionPolicy: ROMCollisionPolicy = .skip,
        fileManager: FileManager = .default
    ) -> ROMImportResult {
        let systemsByName = Dictionary(uniqueKeysWithValues: systems.map { ($0.name, $0) })
        var result = ROMImportResult()

        for item in items {
            guard let targetSystemName = item.selectedSystemName,
                  let targetSystem = systemsByName[targetSystemName] else {
                result.skippedCount += 1
                continue
            }

            let destinationDir = targetSystem.romDirectory
            do {
                if !fileManager.fileExists(atPath: destinationDir.path) {
                    try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)
                }

                let primaryDest = destinationDir.appendingPathComponent(item.primaryURL.lastPathComponent)
                if primaryDest.standardizedFileURL == item.primaryURL.standardizedFileURL {
                    result.skippedCount += 1
                    continue
                }
                if fileManager.fileExists(atPath: primaryDest.path) && collisionPolicy == .skip {
                    result.skippedCount += 1
                    continue
                }

                for sourceURL in item.allURLs {
                    let destURL = destinationDir.appendingPathComponent(sourceURL.lastPathComponent)
                    if destURL.standardizedFileURL == sourceURL.standardizedFileURL {
                        continue
                    }
                    try transferFile(
                        from: sourceURL,
                        to: destURL,
                        mode: mode,
                        collisionPolicy: collisionPolicy,
                        fileManager: fileManager
                    )
                }
                result.importedCount += 1
            } catch {
                result.failedItems.append(
                    ImportFailure(fileName: item.displayName, reason: error.localizedDescription)
                )
            }
        }

        return result
    }

    private static func transferFile(
        from sourceURL: URL,
        to destinationURL: URL,
        mode: ROMImportMode,
        collisionPolicy: ROMCollisionPolicy,
        fileManager: FileManager
    ) throws {
        if fileManager.fileExists(atPath: destinationURL.path) {
            if collisionPolicy == .overwrite {
                try fileManager.removeItem(at: destinationURL)
            } else {
                return
            }
        }

        switch mode {
        case .copy:
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        case .move:
            do {
                try fileManager.moveItem(at: sourceURL, to: destinationURL)
            } catch {
                // Cross-volume fallback: copy then remove original.
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                try fileManager.removeItem(at: sourceURL)
            }
        }
    }
}
