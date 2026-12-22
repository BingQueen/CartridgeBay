import Foundation

/// Parsed subset of ES-DE's `es_settings.xml`.
public struct ESDESettings: Sendable, Equatable {
    public var romDirectoryRaw: String?
    public var mediaDirectoryRaw: String?
    public var alternativeEmulators: [String: String]

    public init(
        romDirectoryRaw: String? = nil,
        mediaDirectoryRaw: String? = nil,
        alternativeEmulators: [String: String] = [:]
    ) {
        self.romDirectoryRaw = romDirectoryRaw
        self.mediaDirectoryRaw = mediaDirectoryRaw
        self.alternativeEmulators = alternativeEmulators
    }
}

/// Resolved filesystem paths following ES-DE conventions on macOS.
public struct ESDEPaths: Sendable, Equatable {
    public var esdeDataDirectory: URL
    public var romsDirectory: URL
    public var mediaDirectory: URL
    public var esdeAppURL: URL

    public init(
        esdeDataDirectory: URL,
        romsDirectory: URL,
        mediaDirectory: URL,
        esdeAppURL: URL = URL(fileURLWithPath: "/Applications/ES-DE.app", isDirectory: true) // NOSONAR
    ) {
        self.esdeDataDirectory = esdeDataDirectory.standardizedFileURL
        self.romsDirectory = romsDirectory.standardizedFileURL
        self.mediaDirectory = mediaDirectory.standardizedFileURL
        self.esdeAppURL = esdeAppURL.standardizedFileURL
    }

    /// Creates default macOS ES-DE paths, applying overrides from `es_settings.xml` when present.
    public static func defaultPaths(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        esdeDataDirectoryOverride: URL? = nil,
        romsDirectoryOverride: URL? = nil,
        mediaDirectoryOverride: URL? = nil,
        esdeAppURLOverride: URL? = nil
    ) -> ESDEPaths {
        let dataDir = esdeDataDirectoryOverride
            ?? homeDirectory.appendingPathComponent("ES-DE", isDirectory: true)
        let settingsURL = dataDir
            .appendingPathComponent("settings", isDirectory: true)
            .appendingPathComponent("es_settings.xml", isDirectory: false)
        let settings = (try? ESDESettingsParser.parse(fileURL: settingsURL)) ?? ESDESettings()

        let resolvedROMs: URL
        if let romsDirectoryOverride {
            resolvedROMs = romsDirectoryOverride
        } else if let raw = settings.romDirectoryRaw, !raw.isEmpty {
            resolvedROMs = expandTilde(in: raw, homeDirectory: homeDirectory)
        } else {
            resolvedROMs = homeDirectory.appendingPathComponent("ROMs", isDirectory: true)
        }

        let resolvedMedia: URL
        if let mediaDirectoryOverride {
            resolvedMedia = mediaDirectoryOverride
        } else if let raw = settings.mediaDirectoryRaw, !raw.isEmpty {
            resolvedMedia = expandTilde(in: raw, homeDirectory: homeDirectory)
        } else {
            resolvedMedia = dataDir.appendingPathComponent("downloaded_media", isDirectory: true)
        }

        let resolvedAppURL = esdeAppURLOverride
            ?? URL(fileURLWithPath: "/Applications/ES-DE.app", isDirectory: true) // NOSONAR

        return ESDEPaths(
            esdeDataDirectory: dataDir,
            romsDirectory: resolvedROMs,
            mediaDirectory: resolvedMedia,
            esdeAppURL: resolvedAppURL
        )
    }

    /// Expands a leading `~` or `~/` using the provided home directory.
    public static func expandTilde(
        in path: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" {
            return homeDirectory.standardizedFileURL
        }
        if trimmed.hasPrefix("~/") {
            let relative = String(trimmed.dropFirst(2))
            return homeDirectory.appendingPathComponent(relative).standardizedFileURL
        }
        return URL(fileURLWithPath: trimmed).standardizedFileURL
    }

    public var settingsFileURL: URL {
        esdeDataDirectory
            .appendingPathComponent("settings", isDirectory: true)
            .appendingPathComponent("es_settings.xml", isDirectory: false)
    }

    public var gamelistsDirectory: URL {
        esdeDataDirectory.appendingPathComponent("gamelists", isDirectory: true)
    }

    public var customSystemsDirectory: URL {
        esdeDataDirectory.appendingPathComponent("custom_systems", isDirectory: true)
    }

    public var bundledSystemsDirectory: URL {
        esdeAppURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("systems", isDirectory: true)
            .appendingPathComponent("macos", isDirectory: true)
    }

    public var bundledSystemsXMLURL: URL {
        bundledSystemsDirectory.appendingPathComponent("es_systems.xml", isDirectory: false)
    }

    public var customSystemsXMLURL: URL {
        customSystemsDirectory.appendingPathComponent("es_systems.xml", isDirectory: false)
    }

    public var bundledFindRulesXMLURL: URL {
        bundledSystemsDirectory.appendingPathComponent("es_find_rules.xml", isDirectory: false)
    }

    public var customFindRulesXMLURL: URL {
        customSystemsDirectory.appendingPathComponent("es_find_rules.xml", isDirectory: false)
    }

    public func gamelistURL(for systemName: String) -> URL {
        gamelistsDirectory
            .appendingPathComponent(systemName, isDirectory: true)
            .appendingPathComponent("gamelist.xml", isDirectory: false)
    }

    public func mediaSystemDirectory(for systemName: String) -> URL {
        mediaDirectory.appendingPathComponent(systemName, isDirectory: true)
    }
}
