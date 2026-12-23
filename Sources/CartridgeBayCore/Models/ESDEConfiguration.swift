import Foundation

/// Parsed subset of ES-DE's `es_settings.xml`.
public struct ESDESettings: Sendable, Equatable {
    public var romDirectoryRaw: String?
    public var mediaDirectoryRaw: String?
    public var alternativeEmulators: [String: String]
    /// Raw `ApplicationLanguage` value (e.g. `automatic`, `zh_CN`), or `nil` when absent.
    public var applicationLanguageRaw: String?

    public init(
        romDirectoryRaw: String? = nil,
        mediaDirectoryRaw: String? = nil,
        alternativeEmulators: [String: String] = [:],
        applicationLanguageRaw: String? = nil
    ) {
        self.romDirectoryRaw = romDirectoryRaw
        self.mediaDirectoryRaw = mediaDirectoryRaw
        self.alternativeEmulators = alternativeEmulators
        self.applicationLanguageRaw = applicationLanguageRaw
    }
}

/// Resolved filesystem paths following ES-DE conventions on macOS.
public struct ESDEPaths: Sendable, Equatable {
    public var esdeDataDirectory: URL
    public var romsDirectory: URL
    public var mediaDirectory: URL
    public var esdeAppURL: URL
    public var biosDirectory: URL?
    public var emulatorsDirectory: URL?
    public var savesDirectory: URL?

    public init(
        esdeDataDirectory: URL,
        romsDirectory: URL,
        mediaDirectory: URL,
        esdeAppURL: URL = URL(fileURLWithPath: "/Applications/ES-DE.app", isDirectory: true),
        biosDirectory: URL? = nil,
        emulatorsDirectory: URL? = nil,
        savesDirectory: URL? = nil
    ) {
        self.esdeDataDirectory = esdeDataDirectory.standardizedFileURL
        self.romsDirectory = romsDirectory.standardizedFileURL
        self.mediaDirectory = mediaDirectory.standardizedFileURL
        self.esdeAppURL = esdeAppURL.standardizedFileURL
        self.biosDirectory = biosDirectory?.standardizedFileURL
        self.emulatorsDirectory = emulatorsDirectory?.standardizedFileURL
        self.savesDirectory = savesDirectory?.standardizedFileURL
    }

    /// Creates default macOS ES-DE paths, applying overrides from `es_settings.xml` when present.
    public static func defaultPaths(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        esdeDataDirectoryOverride: URL? = nil,
        romsDirectoryOverride: URL? = nil,
        mediaDirectoryOverride: URL? = nil,
        esdeAppURLOverride: URL? = nil,
        biosDirectoryOverride: URL? = nil,
        emulatorsDirectoryOverride: URL? = nil,
        bundledAppsDirectory: URL? = BundledAppsLocator.defaultDirectory,
        fileManager: FileManager = .default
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

        let resolvedAppURL = resolveESDEAppURL(
            override: esdeAppURLOverride,
            bundledAppsDirectory: bundledAppsDirectory,
            emulatorsDirectory: emulatorsDirectoryOverride,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        )

        return ESDEPaths(
            esdeDataDirectory: dataDir,
            romsDirectory: resolvedROMs,
            mediaDirectory: resolvedMedia,
            esdeAppURL: resolvedAppURL,
            biosDirectory: biosDirectoryOverride,
            emulatorsDirectory: emulatorsDirectoryOverride
        )
    }

    public struct DirectoryOverrides: Sendable, Equatable {
        public var esdeData: URL?
        public var roms: URL?
        public var media: URL?
        public var esdeApp: URL?
        public var bios: URL?
        public var emulators: URL?
        public var saves: URL?

        public init(
            esdeData: URL? = nil,
            roms: URL? = nil,
            media: URL? = nil,
            esdeApp: URL? = nil,
            bios: URL? = nil,
            emulators: URL? = nil,
            saves: URL? = nil
        ) {
            self.esdeData = esdeData
            self.roms = roms
            self.media = media
            self.esdeApp = esdeApp
            self.bios = bios
            self.emulators = emulators
            self.saves = saves
        }
    }

    /// Creates Portable mode paths rooted at `rootDirectory`, with optional per-directory overrides.
    public static func portablePaths(
        rootDirectory: URL = PortableWorkspaceLayout.defaultRootDirectory(),
        overrides: DirectoryOverrides = DirectoryOverrides(),
        bundledAppsDirectory: URL? = BundledAppsLocator.defaultDirectory,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> ESDEPaths {
        let layout = PortableWorkspaceLayout(rootDirectory: rootDirectory)
        let dataDir = overrides.esdeData ?? layout.esdeDataDirectory
        let romsDir = overrides.roms ?? layout.romsDirectory
        let mediaDir = overrides.media ?? dataDir.appendingPathComponent("downloaded_media", isDirectory: true)
        let biosDir = overrides.bios ?? layout.biosDirectory
        let emulatorsDir = overrides.emulators ?? layout.emulatorsDirectory
        let savesDir = overrides.saves ?? layout.savesDirectory

        let resolvedAppURL = resolveESDEAppURL(
            override: overrides.esdeApp,
            bundledAppsDirectory: bundledAppsDirectory,
            emulatorsDirectory: emulatorsDir,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        )

        return ESDEPaths(
            esdeDataDirectory: dataDir,
            romsDirectory: romsDir,
            mediaDirectory: mediaDir,
            esdeAppURL: resolvedAppURL,
            biosDirectory: biosDir,
            emulatorsDirectory: emulatorsDir,
            savesDirectory: savesDir
        )
    }

    /// Resolves `ES-DE.app` in priority order:
    /// explicit override → bundled inside `CartridgeBay.app` → portable/custom `emulators/` → `/Applications` → `~/Applications`.
    public static func resolveESDEAppURL(
        override: URL? = nil,
        bundledAppsDirectory: URL? = BundledAppsLocator.defaultDirectory,
        emulatorsDirectory: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> URL {
        if let override {
            return override.standardizedFileURL
        }
        if let bundled = BundledAppsLocator.findBundledApp(
            bundleNames: ["ES-DE.app"],
            in: bundledAppsDirectory,
            fileManager: fileManager
        ) {
            return bundled
        }
        if let emulatorsDirectory {
            let portableApp = emulatorsDirectory.appendingPathComponent("ES-DE.app", isDirectory: true)
            if fileManager.fileExists(atPath: portableApp.path) {
                return portableApp.standardizedFileURL
            }
        }
        let systemApp = URL(fileURLWithPath: "/Applications/ES-DE.app", isDirectory: true)
        if fileManager.fileExists(atPath: systemApp.path) {
            return systemApp
        }
        let userApp = homeDirectory
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("ES-DE.app", isDirectory: true)
        if fileManager.fileExists(atPath: userApp.path) {
            return userApp.standardizedFileURL
        }
        return systemApp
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

    /// Candidate locations of ES-DE's bundled macOS system definitions, in priority order.
    /// Official ES-DE builds ship them in `Contents/Resources/resources/systems/macos`;
    /// the shorter legacy layout is kept as a fallback for custom builds.
    public var bundledSystemsDirectoryCandidates: [URL] {
        let resourcesDir = esdeAppURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
        return [
            resourcesDir
                .appendingPathComponent("resources", isDirectory: true)
                .appendingPathComponent("systems", isDirectory: true)
                .appendingPathComponent("macos", isDirectory: true),
            resourcesDir
                .appendingPathComponent("systems", isDirectory: true)
                .appendingPathComponent("macos", isDirectory: true)
        ]
    }

    public var bundledSystemsDirectory: URL {
        let candidates = bundledSystemsDirectoryCandidates
        let fileManager = FileManager.default
        return candidates.first { dir in
            fileManager.fileExists(atPath: dir.appendingPathComponent("es_systems.xml", isDirectory: false).path)
        } ?? candidates[0]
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
