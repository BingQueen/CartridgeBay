import Foundation

/// How CartridgeBay organizes ROMs, BIOS, emulators, saves, and ES-DE configuration data.
public enum StorageMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Self-contained portable workspace (default): all subdirectories live under one root folder.
    case portable
    /// Traditional macOS layout (`~/ROMs`, `~/ES-DE`, `/Applications`).
    case standard

    public var id: String { rawValue }
}

/// Standard subdirectory layout for CartridgeBay's Portable mode.
public struct PortableWorkspaceLayout: Sendable, Equatable {
    public let rootDirectory: URL

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory.standardizedFileURL
    }

    public static func defaultRootDirectory(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory.appendingPathComponent("CartridgeBay", isDirectory: true).standardizedFileURL
    }

    public var romsDirectory: URL {
        rootDirectory.appendingPathComponent("roms", isDirectory: true)
    }

    public var biosDirectory: URL {
        rootDirectory.appendingPathComponent("bios", isDirectory: true)
    }

    public var emulatorsDirectory: URL {
        rootDirectory.appendingPathComponent("emulators", isDirectory: true)
    }

    public var savesDirectory: URL {
        rootDirectory.appendingPathComponent("saves", isDirectory: true)
    }

    public var esdeDataDirectory: URL {
        rootDirectory.appendingPathComponent("es-de", isDirectory: true)
    }

    public var mediaDirectory: URL {
        esdeDataDirectory.appendingPathComponent("downloaded_media", isDirectory: true)
    }

    public var allManagedDirectories: [URL] {
        [
            rootDirectory,
            romsDirectory,
            biosDirectory,
            emulatorsDirectory,
            savesDirectory,
            esdeDataDirectory,
            mediaDirectory
        ]
    }

    /// Creates the portable workspace directory structure if it does not already exist.
    public func ensureDirectoriesExist(fileManager: FileManager = .default) throws {
        for directory in allManagedDirectories {
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
        }
    }
}

/// Locates helper applications (such as `ES-DE.app` or standalone emulators) embedded inside `CartridgeBay.app`.
public enum BundledAppsLocator {
    public static let subdirectoryName = "BundledApps"

    /// Default `CartridgeBay.app/Contents/Resources/BundledApps` directory when running from an app bundle.
    public static var defaultDirectory: URL? {
        Bundle.main.resourceURL?.appendingPathComponent(subdirectoryName, isDirectory: true)
    }

    /// Searches `bundledDirectory` for the first existing `.app` bundle matching `bundleNames`.
    public static func findBundledApp(
        bundleNames: [String],
        in bundledDirectory: URL? = defaultDirectory,
        fileManager: FileManager = .default
    ) -> URL? {
        guard let bundledDirectory else { return nil }
        for name in bundleNames {
            let candidate = bundledDirectory.appendingPathComponent(name, isDirectory: true)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate.standardizedFileURL
            }
        }
        return nil
    }

    /// Returns `true` when `appURL` resides inside `bundledDirectory`.
    public static func isBundledApp(
        _ appURL: URL,
        in bundledDirectory: URL? = defaultDirectory
    ) -> Bool {
        guard let bundledDirectory else { return false }
        let normalizedBundle = bundledDirectory.standardizedFileURL.path
        let normalizedApp = appURL.standardizedFileURL.path
        return normalizedApp == normalizedBundle || normalizedApp.hasPrefix(normalizedBundle + "/")
    }
}
