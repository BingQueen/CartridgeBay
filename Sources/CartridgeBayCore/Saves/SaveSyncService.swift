import Foundation

public struct EmulatorSaveLocation: Sendable, Equatable, Identifiable {
    public let id: String
    public let emulatorName: String
    public let categoryTitle: String
    public var localizedCategoryTitle: String {
        CartridgeBayL10n.tr("saves.category.\(id)", categoryTitle)
    }
    public let relativePathFromHome: String
    public let cloudSubpath: String

    public init(
        id: String,
        emulatorName: String,
        categoryTitle: String,
        relativePathFromHome: String,
        cloudSubpath: String
    ) {
        self.id = id
        self.emulatorName = emulatorName
        self.categoryTitle = categoryTitle
        self.relativePathFromHome = relativePathFromHome
        self.cloudSubpath = cloudSubpath
    }
}

public enum EmulatorSaveCatalog {
    public static let all: [EmulatorSaveLocation] = [
        EmulatorSaveLocation(
            id: "retroarch-saves",
            emulatorName: "RetroArch",
            categoryTitle: "游戏存档 (.srm / .sav)",
            relativePathFromHome: "Library/Application Support/RetroArch/saves",
            cloudSubpath: "RetroArch/saves"
        ),
        EmulatorSaveLocation(
            id: "retroarch-states",
            emulatorName: "RetroArch",
            categoryTitle: "即时存档 (.state)",
            relativePathFromHome: "Library/Application Support/RetroArch/states",
            cloudSubpath: "RetroArch/states"
        ),
        EmulatorSaveLocation(
            id: "dolphin-gc",
            emulatorName: "Dolphin",
            categoryTitle: "GameCube 记忆卡",
            relativePathFromHome: "Library/Application Support/Dolphin/GC",
            cloudSubpath: "Dolphin/GC"
        ),
        EmulatorSaveLocation(
            id: "dolphin-wii",
            emulatorName: "Dolphin",
            categoryTitle: "Wii 存档数据",
            relativePathFromHome: "Library/Application Support/Dolphin/Wii/title",
            cloudSubpath: "Dolphin/Wii/title"
        ),
        EmulatorSaveLocation(
            id: "pcsx2-memcards",
            emulatorName: "PCSX2",
            categoryTitle: "PS2 记忆卡 (.ps2)",
            relativePathFromHome: "Library/Application Support/PCSX2/memcards",
            cloudSubpath: "PCSX2/memcards"
        ),
        EmulatorSaveLocation(
            id: "duckstation-memcards",
            emulatorName: "DuckStation",
            categoryTitle: "PS1 记忆卡 (.mcd)",
            relativePathFromHome: "Library/Application Support/DuckStation/memcards",
            cloudSubpath: "DuckStation/memcards"
        ),
        EmulatorSaveLocation(
            id: "ppsspp-savedata",
            emulatorName: "PPSSPP",
            categoryTitle: "PSP 存档目录",
            relativePathFromHome: ".config/ppsspp/PSP/SAVEDATA",
            cloudSubpath: "PPSSPP/SAVEDATA"
        ),
        EmulatorSaveLocation(
            id: "rpcs3-savedata",
            emulatorName: "RPCS3",
            categoryTitle: "PS3 游戏存档",
            relativePathFromHome: "Library/Application Support/rpcs3/dev_hdd0/home/00000001/savedata",
            cloudSubpath: "RPCS3/savedata"
        ),
        EmulatorSaveLocation(
            id: "cemu-saves",
            emulatorName: "Cemu",
            categoryTitle: "Wii U 游戏存档",
            relativePathFromHome: "Library/Application Support/Cemu/mlc01/usr/save",
            cloudSubpath: "Cemu/save"
        ),
        EmulatorSaveLocation(
            id: "azahar-sdmc",
            emulatorName: "Azahar",
            categoryTitle: "3DS 虚拟 SD 卡与存档",
            relativePathFromHome: "Library/Application Support/Azahar/sdmc",
            cloudSubpath: "Azahar/sdmc"
        ),
        EmulatorSaveLocation(
            id: "flycast-data",
            emulatorName: "Flycast",
            categoryTitle: "Dreamcast 记忆卡 (VMU)",
            relativePathFromHome: "Library/Application Support/Flycast/data",
            cloudSubpath: "Flycast/data"
        ),
        EmulatorSaveLocation(
            id: "vita3k-savedata",
            emulatorName: "Vita3K",
            categoryTitle: "PS Vita 存档数据",
            relativePathFromHome: "Library/Application Support/Vita3K/Vita3K/ux0/user/00/savedata",
            cloudSubpath: "Vita3K/savedata"
        )
    ]
}

public enum SaveSyncLinkState: Sendable, Equatable {
    case missingLocal
    case localOnly(fileCount: Int, totalBytes: Int64)
    case linkedToCloud(targetURL: URL, fileCount: Int, totalBytes: Int64)
}

public struct SaveLocationStatus: Sendable, Equatable, Identifiable {
    public var id: String { location.id }
    public let location: EmulatorSaveLocation
    public let localURL: URL
    public let cloudURL: URL
    public let state: SaveSyncLinkState

    public init(
        location: EmulatorSaveLocation,
        localURL: URL,
        cloudURL: URL,
        state: SaveSyncLinkState
    ) {
        self.location = location
        self.localURL = localURL
        self.cloudURL = cloudURL
        self.state = state
    }
}

public enum SaveSyncError: Error, LocalizedError, Equatable {
    case notALink(String)
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .notALink(let name):
            return CartridgeBayL10n.fmt("error.saves.notALink", "%@ 当前不是符号链接，无需解除。", name)
        case .operationFailed(let reason):
            return CartridgeBayL10n.fmt("error.saves.opFailed", "存档同步操作失败：%@", reason)
        }
    }
}

/// Manages emulator save inspection, timestamped local backups, and zero-data-loss iCloud/Cloud symlinks.
public struct SaveSyncService: @unchecked Sendable {
    private let homeDirectory: URL
    private let fileManager: FileManager

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) {
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
    }

    public static func defaultICloudRoot(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
            .appendingPathComponent("CartridgeBay Saves", isDirectory: true)
    }

    public func inspectAll(
        locations: [EmulatorSaveLocation] = EmulatorSaveCatalog.all,
        cloudRoot: URL? = nil
    ) -> [SaveLocationStatus] {
        let effectiveCloudRoot = cloudRoot ?? Self.defaultICloudRoot(homeDirectory: homeDirectory)
        return locations.map { inspect(location: $0, cloudRoot: effectiveCloudRoot) }
    }

    public func inspect(location: EmulatorSaveLocation, cloudRoot: URL) -> SaveLocationStatus {
        let localURL = homeDirectory.appendingPathComponent(location.relativePathFromHome, isDirectory: true)
        let cloudURL = cloudRoot.appendingPathComponent(location.cloudSubpath, isDirectory: true)

        if let destination = try? fileManager.destinationOfSymbolicLink(atPath: localURL.path) {
            let resolvedURL: URL
            if destination.hasPrefix("/") {
                resolvedURL = URL(fileURLWithPath: destination, isDirectory: true).standardizedFileURL
            } else {
                resolvedURL = localURL
                    .deletingLastPathComponent()
                    .appendingPathComponent(destination, isDirectory: true)
                    .standardizedFileURL
            }
            let stats = measureDirectory(at: resolvedURL)
            return SaveLocationStatus(
                location: location,
                localURL: localURL,
                cloudURL: cloudURL,
                state: .linkedToCloud(targetURL: resolvedURL, fileCount: stats.fileCount, totalBytes: stats.totalBytes)
            )
        }

        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: localURL.path, isDirectory: &isDir), isDir.boolValue else {
            return SaveLocationStatus(
                location: location,
                localURL: localURL,
                cloudURL: cloudURL,
                state: .missingLocal
            )
        }

        let stats = measureDirectory(at: localURL)
        return SaveLocationStatus(
            location: location,
            localURL: localURL,
            cloudURL: cloudURL,
            state: .localOnly(fileCount: stats.fileCount, totalBytes: stats.totalBytes)
        )
    }

    /// Creates a timestamped snapshot copy of every existing save folder inside `destinationRoot`.
    @discardableResult
    public func backupSnapshot(
        locations: [EmulatorSaveLocation] = EmulatorSaveCatalog.all,
        destinationRoot: URL,
        date: Date = Date()
    ) throws -> URL {
        let stamp = Self.timestampString(from: date)
        let snapshotDir = destinationRoot
            .appendingPathComponent("CartridgeBay-Saves-\(stamp)", isDirectory: true)
        try fileManager.createDirectory(at: snapshotDir, withIntermediateDirectories: true)

        for location in locations {
            let localURL = homeDirectory.appendingPathComponent(location.relativePathFromHome, isDirectory: true)
            let sourceURL = localURL.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            let targetURL = snapshotDir.appendingPathComponent(location.cloudSubpath, isDirectory: true)
            try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: targetURL.path) {
                try fileManager.removeItem(at: targetURL)
            }
            try fileManager.copyItem(at: sourceURL, to: targetURL)
        }

        return snapshotDir
    }

    /// Safely migrates existing saves into `cloudRoot/<cloudSubpath>` (keeping newer versions and
    /// preserving any overwritten copies under `.conflicts/`) and replaces the local path with a symlink.
    public func enableCloudSymlink(
        for location: EmulatorSaveLocation,
        cloudRoot: URL? = nil,
        date: Date = Date()
    ) throws {
        let effectiveCloudRoot = cloudRoot ?? Self.defaultICloudRoot(homeDirectory: homeDirectory)
        let localURL = homeDirectory.appendingPathComponent(location.relativePathFromHome, isDirectory: true)
        let cloudURL = effectiveCloudRoot.appendingPathComponent(location.cloudSubpath, isDirectory: true)

        // Ensure cloud destination exists
        try fileManager.createDirectory(at: cloudURL, withIntermediateDirectories: true)

        // Already a symlink?
        if let existingDest = try? fileManager.destinationOfSymbolicLink(atPath: localURL.path) {
            let resolvedExisting = existingDest.hasPrefix("/")
                ? URL(fileURLWithPath: existingDest).standardizedFileURL
                : localURL.deletingLastPathComponent().appendingPathComponent(existingDest).standardizedFileURL
            if resolvedExisting == cloudURL.standardizedFileURL {
                return
            }
            try fileManager.removeItem(at: localURL)
            try fileManager.createSymbolicLink(at: localURL, withDestinationURL: cloudURL)
            return
        }

        let parentDir = localURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: localURL.path, isDirectory: &isDir), isDir.boolValue {
            // Merge local contents into cloud folder without losing older/conflicting versions
            try mergeDirectory(from: localURL, into: cloudURL, date: date)

            let stamp = Self.timestampString(from: date)
            let backupURL = parentDir.appendingPathComponent(
                "\(localURL.lastPathComponent).pre-cloud-\(stamp).bak",
                isDirectory: true
            )
            try fileManager.moveItem(at: localURL, to: backupURL)

            do {
                try fileManager.createSymbolicLink(at: localURL, withDestinationURL: cloudURL)
            } catch {
                // Roll back so user never loses their local directory
                try? fileManager.moveItem(at: backupURL, to: localURL)
                throw SaveSyncError.operationFailed(
                    CartridgeBayL10n.fmt("error.saves.symlinkFailed", "创建符号链接失败：%@", error.localizedDescription)
                )
            }
        } else {
            try fileManager.createSymbolicLink(at: localURL, withDestinationURL: cloudURL)
        }
    }

    /// Replaces a cloud symlink with a real local directory copied from the cloud target.
    public func disableCloudSymlink(for location: EmulatorSaveLocation) throws {
        let localURL = homeDirectory.appendingPathComponent(location.relativePathFromHome, isDirectory: true)
        guard (try? fileManager.destinationOfSymbolicLink(atPath: localURL.path)) != nil else {
            throw SaveSyncError.notALink(location.emulatorName)
        }

        let resolvedTarget = localURL.resolvingSymlinksInPath()
        let parentDir = localURL.deletingLastPathComponent()
        let stagingURL = parentDir.appendingPathComponent(
            ".\(localURL.lastPathComponent).unlink-\(UUID().uuidString)",
            isDirectory: true
        )

        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: resolvedTarget.path, isDirectory: &isDir), isDir.boolValue {
            try fileManager.copyItem(at: resolvedTarget, to: stagingURL)
        } else {
            try fileManager.createDirectory(at: stagingURL, withIntermediateDirectories: true)
        }

        try fileManager.removeItem(at: localURL)
        do {
            try fileManager.moveItem(at: stagingURL, to: localURL)
        } catch {
            try? fileManager.createSymbolicLink(at: localURL, withDestinationURL: resolvedTarget)
            try? fileManager.removeItem(at: stagingURL)
            throw SaveSyncError.operationFailed(
                CartridgeBayL10n.fmt("error.saves.restoreLocalFailed", "恢复本地目录失败：%@", error.localizedDescription)
            )
        }
    }

    // MARK: - Helpers

    private func mergeDirectory(from sourceDir: URL, into destDir: URL, date: Date) throws {
        guard let enumerator = fileManager.enumerator(
            at: sourceDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let sourceComponents = sourceDir.standardizedFileURL.pathComponents
        let stamp = Self.timestampString(from: date)
        let conflictsRoot = destDir.appendingPathComponent(".conflicts", isDirectory: true)

        for case let itemURL as URL in enumerator {
            let stdItem = itemURL.standardizedFileURL
            guard let values = try? stdItem.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]) else {
                continue
            }
            let itemComponents = stdItem.pathComponents
            guard itemComponents.count > sourceComponents.count else { continue }
            let relative = itemComponents.dropFirst(sourceComponents.count).joined(separator: "/")
            let targetURL = destDir.appendingPathComponent(relative)

            if values.isDirectory == true {
                try fileManager.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }
            guard values.isRegularFile == true else { continue }

            try fileManager.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !fileManager.fileExists(atPath: targetURL.path) {
                try fileManager.copyItem(at: stdItem, to: targetURL)
                continue
            }

            let sourceDate = values.contentModificationDate ?? .distantPast
            let destValues = try? targetURL.resourceValues(forKeys: [.contentModificationDateKey])
            let destDate = destValues?.contentModificationDate ?? .distantPast

            // Preserve the losing version inside `.conflicts/` so zero progress is ever lost.
            if sourceDate > destDate {
                let conflictURL = conflictsRoot.appendingPathComponent("\(stamp)/cloud-\(relative)")
                try fileManager.createDirectory(at: conflictURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fileManager.copyItem(at: targetURL, to: conflictURL)
                try fileManager.removeItem(at: targetURL)
                try fileManager.copyItem(at: stdItem, to: targetURL)
            } else if destDate > sourceDate {
                let conflictURL = conflictsRoot.appendingPathComponent("\(stamp)/local-\(relative)")
                try fileManager.createDirectory(at: conflictURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? fileManager.copyItem(at: stdItem, to: conflictURL)
            }
        }
    }

    private func measureDirectory(at url: URL) -> (fileCount: Int, totalBytes: Int64) {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            return (0, 0)
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }

        var count = 0
        var bytes: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            count += 1
            bytes += Int64(values.fileSize ?? 0)
        }
        return (count, bytes)
    }

    private static func timestampString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
