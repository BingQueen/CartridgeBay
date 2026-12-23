import Foundation

/// How CartridgeBay checks for updates and obtains a macOS installer for a managed emulator.
public enum EmulatorReleaseSource: Sendable, Equatable {
    /// Checks `https://api.github.com/repos/<owner>/<repo>/releases/latest` and picks the best macOS asset.
    case githubRelease(owner: String, repo: String, assetKeywords: [String])
    /// Reads latest RetroArch tag from GitHub Releases and constructs the official Metal Universal DMG URL.
    case retroArchMetal(githubOwner: String, githubRepo: String)
    /// Checks latest version tag on GitHub, opening the official download page for installation.
    case githubTagWithDownloadPage(owner: String, repo: String, downloadPageURL: URL)
    /// Reads latest version and direct macOS archive/DMG URL from the official Homebrew Cask JSON API.
    case homebrewCask(token: String, downloadPageURL: URL)
    /// Opens the official download page directly (no automated API check).
    case downloadPageOnly(URL)
}

/// Curated macOS emulator metadata entry shown in the Emulator Manager.
public struct ManagedEmulatorDescriptor: Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public var localizedSubtitle: String {
        CartridgeBayL10n.tr("emulator.subtitle.\(id)", subtitle)
    }
    public let appBundleNames: [String]
    public let releaseSource: EmulatorReleaseSource
    public let homepageURL: URL
    public let supportsConfigSync: Bool

    /// Whether CartridgeBay can automatically resolve a macOS archive/DMG URL and install this app in one click.
    public var supportsAutomatedInstall: Bool {
        switch releaseSource {
        case .githubRelease, .retroArchMetal, .homebrewCask:
            return true
        case .githubTagWithDownloadPage, .downloadPageOnly:
            return false
        }
    }

    /// Best web page for manual download when automated installation fails.
    public var preferredDownloadPageURL: URL {
        switch releaseSource {
        case .downloadPageOnly(let url), .githubTagWithDownloadPage(_, _, let url), .homebrewCask(_, let url):
            return url
        case .githubRelease(let owner, let repo, _):
            return URL(string: "https://github.com/\(owner)/\(repo)/releases") ?? homepageURL
        case .retroArchMetal:
            return URL(string: "https://www.retroarch.com/?page=platforms") ?? homepageURL
        }
    }

    public init(
        id: String,
        displayName: String,
        subtitle: String,
        appBundleNames: [String],
        releaseSource: EmulatorReleaseSource,
        homepageURL: URL,
        supportsConfigSync: Bool
    ) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.appBundleNames = appBundleNames
        self.releaseSource = releaseSource
        self.homepageURL = homepageURL
        self.supportsConfigSync = supportsConfigSync
    }
}

/// Built-in catalog of popular macOS standalone emulators and ES-DE.
/// Official upstream links are intentionally static catalog metadata (`NOSONAR`).
public enum EmulatorCatalog {
    public static let all: [ManagedEmulatorDescriptor] = [
        ManagedEmulatorDescriptor(
            id: "es-de",
            displayName: "ES-DE",
            subtitle: "大屏手柄前端（Big Picture 模式）",
            appBundleNames: ["ES-DE.app"],
            releaseSource: .homebrewCask(
                token: "es-de",
                downloadPageURL: URL(string: "https://es-de.org/#Download")!
            ),
            homepageURL: URL(string: "https://es-de.org/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "retroarch",
            displayName: "RetroArch",
            subtitle: "多机种核心引擎（NES / SNES / GBA / N64 / MD / Arcade）",
            appBundleNames: ["RetroArch.app"],
            releaseSource: .retroArchMetal(githubOwner: "libretro", githubRepo: "RetroArch"),
            homepageURL: URL(string: "https://www.retroarch.com/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "dolphin",
            displayName: "Dolphin",
            subtitle: "Nintendo GameCube / Wii",
            appBundleNames: ["Dolphin.app"],
            releaseSource: .homebrewCask(
                token: "dolphin",
                downloadPageURL: URL(string: "https://dolphin-emu.org/download/")!
            ),
            homepageURL: URL(string: "https://dolphin-emu.org/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "pcsx2",
            displayName: "PCSX2",
            subtitle: "Sony PlayStation 2",
            appBundleNames: ["PCSX2.app", "PCSX2-Qt.app"],
            releaseSource: .githubRelease(owner: "PCSX2", repo: "pcsx2", assetKeywords: ["macos"]),
            homepageURL: URL(string: "https://pcsx2.net/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "duckstation",
            displayName: "DuckStation",
            subtitle: "Sony PlayStation 1",
            appBundleNames: ["DuckStation.app"],
            releaseSource: .githubRelease(owner: "stenzek", repo: "duckstation", assetKeywords: ["mac"]),
            homepageURL: URL(string: "https://www.duckstation.org/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "ppsspp",
            displayName: "PPSSPP",
            subtitle: "Sony PlayStation Portable",
            appBundleNames: ["PPSSPPSDL.app", "PPSSPP.app"],
            releaseSource: .homebrewCask(
                token: "ppsspp-emulator",
                downloadPageURL: URL(string: "https://www.ppsspp.org/download/")!
            ),
            homepageURL: URL(string: "https://www.ppsspp.org/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "snes9x",
            displayName: "Snes9x",
            subtitle: "Super Nintendo（轻量独立版）",
            appBundleNames: ["Snes9x.app"],
            releaseSource: .githubRelease(owner: "snes9xgit", repo: "snes9x", assetKeywords: ["mac", "osx"]),
            homepageURL: URL(string: "https://www.snes9x.com/")!,
            supportsConfigSync: false
        ),
        rpcs3Descriptor(),
        ManagedEmulatorDescriptor(
            id: "cemu",
            displayName: "Cemu",
            subtitle: "Nintendo Wii U",
            appBundleNames: ["Cemu.app"],
            releaseSource: .githubRelease(owner: "cemu-project", repo: "Cemu", assetKeywords: ["macos", "osx"]),
            homepageURL: URL(string: "https://cemu.info/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "azahar",
            displayName: "Azahar",
            subtitle: "Nintendo 3DS",
            appBundleNames: ["Azahar.app"],
            releaseSource: .githubRelease(owner: "azahar-emu", repo: "azahar", assetKeywords: ["macos"]),
            homepageURL: URL(string: "https://azahar-emu.org/")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "melonds",
            displayName: "melonDS",
            subtitle: "Nintendo DS / DSi",
            appBundleNames: ["melonDS.app"],
            releaseSource: .githubRelease(owner: "melonDS-emu", repo: "melonDS", assetKeywords: ["mac", "macos", "osx"]),
            homepageURL: URL(string: "https://melonds.kuribo64.net/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "mgba",
            displayName: "mGBA",
            subtitle: "Game Boy / GBC / GBA",
            appBundleNames: ["mGBA.app"],
            releaseSource: .githubRelease(owner: "mgba-emu", repo: "mgba", assetKeywords: ["macos", "osx"]),
            homepageURL: URL(string: "https://mgba.io/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "flycast",
            displayName: "Flycast",
            subtitle: "Sega Dreamcast / NAOMI / Atomiswave",
            appBundleNames: ["Flycast.app"],
            releaseSource: .githubRelease(owner: "flyinghead", repo: "flycast", assetKeywords: ["macos", "osx"]),
            homepageURL: URL(string: "https://github.com/flyinghead/flycast")!,
            supportsConfigSync: true
        ),
        ManagedEmulatorDescriptor(
            id: "xemu",
            displayName: "xemu",
            subtitle: "Microsoft Xbox（初代）",
            appBundleNames: ["xemu.app"],
            releaseSource: .githubRelease(owner: "xemu-project", repo: "xemu", assetKeywords: ["macos"]),
            homepageURL: URL(string: "https://xemu.app/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "ares",
            displayName: "ares",
            subtitle: "多机种高精度模拟（NES / SNES / N64 / MD / Saturn / PCE）",
            appBundleNames: ["ares.app"],
            releaseSource: .githubRelease(owner: "ares-emulator", repo: "ares", assetKeywords: ["macos"]),
            homepageURL: URL(string: "https://ares-emu.net/")!,
            supportsConfigSync: false
        ),
        ManagedEmulatorDescriptor(
            id: "vita3k",
            displayName: "Vita3K",
            subtitle: "Sony PlayStation Vita",
            appBundleNames: ["Vita3K.app"],
            releaseSource: .githubRelease(owner: "Vita3K", repo: "Vita3K", assetKeywords: ["macos"]),
            homepageURL: URL(string: "https://vita3k.org/")!,
            supportsConfigSync: false
        )
    ]

    private static func rpcs3Descriptor() -> ManagedEmulatorDescriptor {
        #if arch(arm64)
        let releaseSource: EmulatorReleaseSource = .githubRelease(
            owner: "RPCS3",
            repo: "rpcs3-binaries-mac-arm64",
            assetKeywords: ["mac", "arm64", "rpcs3"]
        )
        #else
        let releaseSource: EmulatorReleaseSource = .githubRelease(
            owner: "RPCS3",
            repo: "rpcs3-binaries-mac",
            assetKeywords: ["mac", "rpcs3"]
        )
        #endif
        return ManagedEmulatorDescriptor(
            id: "rpcs3",
            displayName: "RPCS3",
            subtitle: "Sony PlayStation 3",
            appBundleNames: ["RPCS3.app"],
            releaseSource: releaseSource,
            homepageURL: URL(string: "https://rpcs3.net/")!,
            supportsConfigSync: false
        )
    }

    public static func descriptor(id: String) -> ManagedEmulatorDescriptor? {
        all.first { $0.id == id }
    }
}
