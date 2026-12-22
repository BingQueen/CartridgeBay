import Foundation

/// How RetroMac checks for updates and obtains a macOS installer for a managed emulator.
public enum EmulatorReleaseSource: Sendable, Equatable {
    /// Checks `https://api.github.com/repos/<owner>/<repo>/releases/latest` and picks the best macOS asset.
    case githubRelease(owner: String, repo: String, assetKeywords: [String])
    /// Reads latest RetroArch tag from GitHub Releases and constructs the official Metal Universal DMG URL.
    case retroArchMetal(githubOwner: String, githubRepo: String)
    /// Checks latest version tag on GitHub, opening the official download page for installation.
    case githubTagWithDownloadPage(owner: String, repo: String, downloadPageURL: URL)
    /// Opens the official download page directly (no automated API check).
    case downloadPageOnly(URL)
}

/// Curated macOS emulator metadata entry shown in the Emulator Manager.
public struct ManagedEmulatorDescriptor: Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public var localizedSubtitle: String {
        RetroMacL10n.tr("emulator.subtitle.\(id)", subtitle)
    }
    public let appBundleNames: [String]
    public let releaseSource: EmulatorReleaseSource
    public let homepageURL: URL
    public let supportsConfigSync: Bool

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
            releaseSource: .downloadPageOnly(URL(string: "https://es-de.org/#Download")!),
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
            releaseSource: .githubTagWithDownloadPage(
                owner: "dolphin-emu",
                repo: "dolphin",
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
            releaseSource: .githubTagWithDownloadPage(
                owner: "hrydgard",
                repo: "ppsspp",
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
        )
    ]

    public static func descriptor(id: String) -> ManagedEmulatorDescriptor? {
        all.first { $0.id == id }
    }
}
