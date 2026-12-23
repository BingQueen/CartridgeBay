import Foundation

public enum AspectRatioPreset: String, Sendable, Codable, CaseIterable, Identifiable {
    case auto
    case classic4x3
    case widescreen16x9

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto:
            return CartridgeBayL10n.tr("preset.aspect.auto", "自动（机种原生比例）")
        case .classic4x3:
            return CartridgeBayL10n.tr("preset.aspect.4x3", "4:3 经典比例")
        case .widescreen16x9:
            return CartridgeBayL10n.tr("preset.aspect.16x9", "16:9 宽屏拉伸")
        }
    }
}

public enum ResolutionScalePreset: Int, Sendable, Codable, CaseIterable, Identifiable {
    case native1x = 1
    case hd2x = 2
    case fhd3x = 3
    case uhd4x = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .native1x:
            return CartridgeBayL10n.tr("preset.scale.1x", "1x 原生分辨率")
        case .hd2x:
            return CartridgeBayL10n.tr("preset.scale.2x", "2x（约 720p）")
        case .fhd3x:
            return CartridgeBayL10n.tr("preset.scale.3x", "3x（约 1080p）")
        case .uhd4x:
            return CartridgeBayL10n.tr("preset.scale.4x", "4x（约 4K）")
        }
    }
}

public enum GraphicsQualityTier: String, Sendable, Codable, CaseIterable, Identifiable {
    case retroOriginal
    case balancedHD
    case ultra4K

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .retroOriginal:
            return CartridgeBayL10n.tr("preset.tier.retro.title", "原汁原味复古")
        case .balancedHD:
            return CartridgeBayL10n.tr("preset.tier.balanced.title", "均衡高清")
        case .ultra4K:
            return CartridgeBayL10n.tr("preset.tier.ultra.title", "极致 4K 高清")
        }
    }

    public var subtitle: String {
        switch self {
        case .retroOriginal:
            return CartridgeBayL10n.tr("preset.tier.retro.desc", "1x 原生分辨率 · 4:3 比例 · 整数像素缩放 · 垂直同步")
        case .balancedHD:
            return CartridgeBayL10n.tr("preset.tier.balanced.desc", "3x (1080p) 内渲染 · 自动机种比例 · 垂直同步 · 兼顾画质与流畅度")
        case .ultra4K:
            return CartridgeBayL10n.tr("preset.tier.ultra.desc", "4x (4K) 内渲染 · 16:9 宽屏 · 垂直同步 · 适合 Apple Silicon 高性能机型")
        }
    }

    public var systemImage: String {
        switch self {
        case .retroOriginal: return "tv.inset.filled"
        case .balancedHD: return "sparkles.tv"
        case .ultra4K: return "4k.tv"
        }
    }

    public var profile: EmulatorPresetProfile {
        switch self {
        case .retroOriginal:
            return EmulatorPresetProfile(
                launchFullscreen: true,
                aspectRatio: .classic4x3,
                integerScaling: true,
                internalResolutionScale: .native1x,
                vsyncEnabled: true,
                controllerAutoConfig: true
            )
        case .balancedHD:
            return EmulatorPresetProfile(
                launchFullscreen: true,
                aspectRatio: .auto,
                integerScaling: false,
                internalResolutionScale: .fhd3x,
                vsyncEnabled: true,
                controllerAutoConfig: true
            )
        case .ultra4K:
            return EmulatorPresetProfile(
                launchFullscreen: true,
                aspectRatio: .widescreen16x9,
                integerScaling: false,
                internalResolutionScale: .uhd4x,
                vsyncEnabled: true,
                controllerAutoConfig: true
            )
        }
    }
}

/// Unified RetroBat-style visual & input preset profile injected into standalone emulators.
public struct EmulatorPresetProfile: Sendable, Codable, Equatable {
    public var launchFullscreen: Bool
    public var aspectRatio: AspectRatioPreset
    public var integerScaling: Bool
    public var internalResolutionScale: ResolutionScalePreset
    public var vsyncEnabled: Bool
    public var controllerAutoConfig: Bool

    public init(
        launchFullscreen: Bool = true,
        aspectRatio: AspectRatioPreset = .auto,
        integerScaling: Bool = false,
        internalResolutionScale: ResolutionScalePreset = .fhd3x,
        vsyncEnabled: Bool = true,
        controllerAutoConfig: Bool = true
    ) {
        self.launchFullscreen = launchFullscreen
        self.aspectRatio = aspectRatio
        self.integerScaling = integerScaling
        self.internalResolutionScale = internalResolutionScale
        self.vsyncEnabled = vsyncEnabled
        self.controllerAutoConfig = controllerAutoConfig
    }

    public var matchingTier: GraphicsQualityTier? {
        GraphicsQualityTier.allCases.first { $0.profile == self }
    }

    public static func defaultConfigURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("CartridgeBay", isDirectory: true)
            .appendingPathComponent("emulator_presets.json", isDirectory: false)
    }

    public static func load(from url: URL = defaultConfigURL()) -> EmulatorPresetProfile {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(EmulatorPresetProfile.self, from: data) else {
            return EmulatorPresetProfile()
        }
        return decoded
    }

    public func save(to url: URL = defaultConfigURL(), fileManager: FileManager = .default) throws {
        let parent = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

public struct ConfigFileChangePlan: Sendable, Equatable, Identifiable {
    public var id: String { "\(emulatorID)::\(fileURL.path)" }
    public let emulatorID: String
    public let emulatorName: String
    public let fileURL: URL
    public let fileExists: Bool
    public let hasBackup: Bool
    public let summaryItems: [String]

    public init(
        emulatorID: String,
        emulatorName: String,
        fileURL: URL,
        fileExists: Bool,
        hasBackup: Bool,
        summaryItems: [String]
    ) {
        self.emulatorID = emulatorID
        self.emulatorName = emulatorName
        self.fileURL = fileURL
        self.fileExists = fileExists
        self.hasBackup = hasBackup
        self.summaryItems = summaryItems
    }

    public static func backupURL(for configURL: URL) -> URL {
        configURL.appendingPathExtension("cartridgebay.bak")
    }
}

public struct ConfigSyncOutcome: Sendable, Equatable {
    public var updatedFiles: [URL]
    public var backedUpFiles: [URL]
    public var failures: [String]

    public init(updatedFiles: [URL] = [], backedUpFiles: [URL] = [], failures: [String] = []) {
        self.updatedFiles = updatedFiles
        self.backedUpFiles = backedUpFiles
        self.failures = failures
    }
}

/// Safely previews, backs up, patches, and restores configuration files across 7 major macOS emulators.
public struct EmulatorConfigSyncService: @unchecked Sendable {
    public static let supportedEmulatorIDs = [
        "retroarch", "dolphin", "pcsx2", "duckstation", "ppsspp", "azahar", "flycast"
    ]

    private let homeDirectory: URL
    private let fileManager: FileManager

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) {
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
    }

    private enum PatchPayload {
        case retroArch([(key: String, value: String)])
        case ini([INIConfigPatcher.SectionUpdate])
    }

    private struct TargetSpec {
        let emulatorID: String
        let emulatorName: String
        let fileURL: URL
        let payload: PatchPayload
        let summaryItems: [String]
    }

    public func buildPlans(
        profile: EmulatorPresetProfile,
        emulatorIDs: [String] = supportedEmulatorIDs
    ) -> [ConfigFileChangePlan] {
        makeTargetSpecs(profile: profile, emulatorIDs: emulatorIDs).map { spec in
            let backup = ConfigFileChangePlan.backupURL(for: spec.fileURL)
            return ConfigFileChangePlan(
                emulatorID: spec.emulatorID,
                emulatorName: spec.emulatorName,
                fileURL: spec.fileURL,
                fileExists: fileManager.fileExists(atPath: spec.fileURL.path),
                hasBackup: fileManager.fileExists(atPath: backup.path),
                summaryItems: spec.summaryItems
            )
        }
    }

    public func apply(
        profile: EmulatorPresetProfile,
        emulatorIDs: [String] = supportedEmulatorIDs
    ) -> ConfigSyncOutcome {
        var outcome = ConfigSyncOutcome()

        for spec in makeTargetSpecs(profile: profile, emulatorIDs: emulatorIDs) {
            do {
                let parentDir = spec.fileURL.deletingLastPathComponent()
                if !fileManager.fileExists(atPath: parentDir.path) {
                    try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
                }

                var originalContent = ""
                if fileManager.fileExists(atPath: spec.fileURL.path) {
                    originalContent = (try? String(contentsOf: spec.fileURL, encoding: .utf8)) ?? ""
                    let backupURL = ConfigFileChangePlan.backupURL(for: spec.fileURL)
                    if !fileManager.fileExists(atPath: backupURL.path) {
                        try fileManager.copyItem(at: spec.fileURL, to: backupURL)
                        outcome.backedUpFiles.append(backupURL)
                    }
                }

                let patched: String
                switch spec.payload {
                case .retroArch(let updates):
                    patched = RetroArchConfigPatcher.patch(content: originalContent, updates: updates)
                case .ini(let updates):
                    patched = INIConfigPatcher.patch(content: originalContent, updates: updates)
                }

                try Data(patched.utf8).write(to: spec.fileURL, options: .atomic)
                outcome.updatedFiles.append(spec.fileURL)
            } catch {
                outcome.failures.append("\(spec.emulatorName)（\(spec.fileURL.lastPathComponent)）：\(error.localizedDescription)")
            }
        }

        return outcome
    }

    /// Restores `.cartridgebay.bak` backups for the specified emulators. Returns the number of restored files.
    public func restoreBackups(for emulatorIDs: [String] = supportedEmulatorIDs) -> Int {
        var restored = 0
        let specs = makeTargetSpecs(profile: EmulatorPresetProfile(), emulatorIDs: emulatorIDs)
        for spec in specs {
            let backupURL = ConfigFileChangePlan.backupURL(for: spec.fileURL)
            guard fileManager.fileExists(atPath: backupURL.path) else { continue }
            do {
                if fileManager.fileExists(atPath: spec.fileURL.path) {
                    try fileManager.removeItem(at: spec.fileURL)
                }
                try fileManager.moveItem(at: backupURL, to: spec.fileURL)
                restored += 1
            } catch {
                continue
            }
        }
        return restored
    }

    // MARK: - Per-Emulator Mappings

    private func makeTargetSpecs(profile: EmulatorPresetProfile, emulatorIDs: [String]) -> [TargetSpec] {
        let selected = Set(emulatorIDs.map { $0.lowercased() })
        var specs: [TargetSpec] = []

        if selected.contains("retroarch") {
            specs.append(retroArchSpec(profile: profile))
        }
        if selected.contains("dolphin") {
            specs.append(contentsOf: dolphinSpecs(profile: profile))
        }
        if selected.contains("pcsx2") {
            specs.append(pcsx2Spec(profile: profile))
        }
        if selected.contains("duckstation") {
            specs.append(duckStationSpec(profile: profile))
        }
        if selected.contains("ppsspp") {
            specs.append(ppssppSpec(profile: profile))
        }
        if selected.contains("azahar") {
            specs.append(azaharSpec(profile: profile))
        }
        if selected.contains("flycast") {
            specs.append(flycastSpec(profile: profile))
        }

        return specs
    }

    /// Maps CartridgeBay / macOS resolved language to RetroArch's `RETRO_LANGUAGE_*` enum integer.
    public static func retroArchLanguageCode(for language: AppLanguage = CartridgeBayL10n.shared.language) -> String {
        let effective: AppLanguage
        if language == .system {
            let preferred = (Locale.preferredLanguages.first ?? "en").lowercased()
            if preferred.hasPrefix("zh-hant") || preferred.hasPrefix("zh-tw") || preferred.hasPrefix("zh-hk") {
                effective = .zhHant
            } else if preferred.hasPrefix("zh") {
                effective = .zhHans
            } else if preferred.hasPrefix("ja") {
                effective = .ja
            } else if preferred.hasPrefix("ko") {
                effective = .ko
            } else {
                effective = .en
            }
        } else {
            effective = language
        }

        switch effective {
        case .en, .system: return "0" // RETRO_LANGUAGE_ENGLISH
        case .ja: return "1"          // RETRO_LANGUAGE_JAPANESE
        case .ko: return "10"         // RETRO_LANGUAGE_KOREAN
        case .zhHant: return "11"     // RETRO_LANGUAGE_CHINESE_TRADITIONAL
        case .zhHans: return "12"     // RETRO_LANGUAGE_CHINESE_SIMPLIFIED
        }
    }

    /// Lightweight pre-launch helper that keeps RetroArch's `user_language` aligned with the app/device language
    /// without altering any other RetroArch settings.
    public func syncRetroArchLanguage(language: AppLanguage = CartridgeBayL10n.shared.language) {
        let cfgURL = homeDirectory.appendingPathComponent("Library/Application Support/RetroArch/config/retroarch.cfg")
        let langCode = Self.retroArchLanguageCode(for: language)
        do {
            try fileManager.createDirectory(at: cfgURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let original = (try? String(contentsOf: cfgURL, encoding: .utf8)) ?? ""
            let patched = RetroArchConfigPatcher.patch(content: original, updates: [("user_language", langCode)])
            if patched != original {
                try Data(patched.utf8).write(to: cfgURL, options: .atomic)
            }
        } catch {
            // Non-fatal: never block game launch if retroarch.cfg is read-only.
        }
    }

    private func retroArchSpec(profile: EmulatorPresetProfile) -> TargetSpec {
        let url = homeDirectory.appendingPathComponent("Library/Application Support/RetroArch/config/retroarch.cfg")
        let aspectIndex: String
        switch profile.aspectRatio {
        case .auto: aspectIndex = "22" // Core provided
        case .classic4x3: aspectIndex = "0"
        case .widescreen16x9: aspectIndex = "1"
        }
        let langCode = Self.retroArchLanguageCode()
        var updates: [(key: String, value: String)] = [
            ("video_fullscreen", profile.launchFullscreen ? "true" : "false"),
            ("video_scale_integer", profile.integerScaling ? "true" : "false"),
            ("video_vsync", profile.vsyncEnabled ? "true" : "false"),
            ("aspect_ratio_index", aspectIndex),
            ("input_autodetect_enable", profile.controllerAutoConfig ? "true" : "false"),
            ("user_language", langCode)
        ]
        if profile.controllerAutoConfig {
            updates.append(("input_joypad_driver", "sdl2"))
        }
        return TargetSpec(
            emulatorID: "retroarch",
            emulatorName: "RetroArch",
            fileURL: url,
            payload: .retroArch(updates),
            summaryItems: [
                "video_fullscreen = \(profile.launchFullscreen)",
                "video_scale_integer = \(profile.integerScaling)",
                "video_vsync = \(profile.vsyncEnabled)",
                "aspect_ratio_index = \(aspectIndex)",
                "input_autodetect_enable = \(profile.controllerAutoConfig)",
                "user_language = \(langCode)"
            ]
        )
    }

    private func dolphinSpecs(profile: EmulatorPresetProfile) -> [TargetSpec] {
        let dolphinINI = homeDirectory.appendingPathComponent("Library/Application Support/Dolphin/Config/Dolphin.ini")
        let dolphinUpdates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "Display", key: "Fullscreen", value: profile.launchFullscreen ? "True" : "False")
        ]
        let mainSpec = TargetSpec(
            emulatorID: "dolphin",
            emulatorName: "Dolphin",
            fileURL: dolphinINI,
            payload: .ini(dolphinUpdates),
            summaryItems: ["[Display] Fullscreen = \(profile.launchFullscreen ? "True" : "False")"]
        )

        let gfxINI = homeDirectory.appendingPathComponent("Library/Application Support/Dolphin/Config/GFX.ini")
        let dolphinAspect: String
        switch profile.aspectRatio {
        case .auto: dolphinAspect = "0"
        case .classic4x3: dolphinAspect = "2"
        case .widescreen16x9: dolphinAspect = "1"
        }
        let gfxUpdates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "Settings", key: "AspectRatio", value: dolphinAspect),
            .init(section: "Settings", key: "InternalResolution", value: String(profile.internalResolutionScale.rawValue)),
            .init(section: "Hardware", key: "VSync", value: profile.vsyncEnabled ? "True" : "False")
        ]
        let gfxSpec = TargetSpec(
            emulatorID: "dolphin",
            emulatorName: "Dolphin",
            fileURL: gfxINI,
            payload: .ini(gfxUpdates),
            summaryItems: [
                "[Settings] AspectRatio = \(dolphinAspect)",
                "[Settings] InternalResolution = \(profile.internalResolutionScale.rawValue)x",
                "[Hardware] VSync = \(profile.vsyncEnabled ? "True" : "False")"
            ]
        )

        return [mainSpec, gfxSpec]
    }

    private func pcsx2Spec(profile: EmulatorPresetProfile) -> TargetSpec {
        let pcsx2INI = homeDirectory.appendingPathComponent("Library/Application Support/PCSX2/inis/PCSX2.ini")
        let pcsx2Aspect: String
        switch profile.aspectRatio {
        case .auto: pcsx2Aspect = "Auto 4:3/3:2"
        case .classic4x3: pcsx2Aspect = "4:3"
        case .widescreen16x9: pcsx2Aspect = "16:9"
        }
        let updates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "UI", key: "StartFullscreen", value: profile.launchFullscreen ? "true" : "false"),
            .init(section: "EmuCore/GS", key: "AspectRatio", value: pcsx2Aspect),
            .init(section: "EmuCore/GS", key: "upscale_multiplier", value: String(profile.internalResolutionScale.rawValue)),
            .init(section: "EmuCore/GS", key: "VsyncEnable", value: profile.vsyncEnabled ? "1" : "0"),
            .init(section: "InputSources", key: "SDL", value: profile.controllerAutoConfig ? "true" : "false")
        ]
        return TargetSpec(
            emulatorID: "pcsx2",
            emulatorName: "PCSX2",
            fileURL: pcsx2INI,
            payload: .ini(updates),
            summaryItems: [
                "[UI] StartFullscreen = \(profile.launchFullscreen)",
                "[EmuCore/GS] AspectRatio = \(pcsx2Aspect)",
                "[EmuCore/GS] upscale_multiplier = \(profile.internalResolutionScale.rawValue)x",
                "[EmuCore/GS] VsyncEnable = \(profile.vsyncEnabled ? "1" : "0")",
                "[InputSources] SDL = \(profile.controllerAutoConfig)"
            ]
        )
    }

    private func duckStationSpec(profile: EmulatorPresetProfile) -> TargetSpec {
        let duckINI = homeDirectory.appendingPathComponent("Library/Application Support/DuckStation/settings.ini")
        let duckAspect: String
        switch profile.aspectRatio {
        case .auto: duckAspect = "Auto (Game Native)"
        case .classic4x3: duckAspect = "4:3"
        case .widescreen16x9: duckAspect = "16:9"
        }
        let updates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "Main", key: "StartFullscreen", value: profile.launchFullscreen ? "true" : "false"),
            .init(section: "Display", key: "AspectRatio", value: duckAspect),
            .init(section: "Display", key: "IntegerScaling", value: profile.integerScaling ? "true" : "false"),
            .init(section: "Display", key: "VSync", value: profile.vsyncEnabled ? "true" : "false"),
            .init(section: "GPU", key: "ResolutionScale", value: String(profile.internalResolutionScale.rawValue)),
            .init(section: "InputSources", key: "SDL", value: profile.controllerAutoConfig ? "true" : "false")
        ]
        return TargetSpec(
            emulatorID: "duckstation",
            emulatorName: "DuckStation",
            fileURL: duckINI,
            payload: .ini(updates),
            summaryItems: [
                "[Main] StartFullscreen = \(profile.launchFullscreen)",
                "[Display] AspectRatio = \(duckAspect)",
                "[Display] IntegerScaling = \(profile.integerScaling)",
                "[GPU] ResolutionScale = \(profile.internalResolutionScale.rawValue)x",
                "[InputSources] SDL = \(profile.controllerAutoConfig)"
            ]
        )
    }

    private func ppssppSpec(profile: EmulatorPresetProfile) -> TargetSpec {
        let ppssppINI = homeDirectory.appendingPathComponent(".config/ppsspp/PSP/SYSTEM/ppsspp.ini")
        let updates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "Graphics", key: "FullScreen", value: profile.launchFullscreen ? "True" : "False"),
            .init(section: "Graphics", key: "InternalResolution", value: String(profile.internalResolutionScale.rawValue)),
            .init(section: "Graphics", key: "VSync", value: profile.vsyncEnabled ? "True" : "False"),
            .init(section: "Graphics", key: "DisplayStretch", value: profile.aspectRatio == .widescreen16x9 ? "True" : "False")
        ]
        return TargetSpec(
            emulatorID: "ppsspp",
            emulatorName: "PPSSPP",
            fileURL: ppssppINI,
            payload: .ini(updates),
            summaryItems: [
                "[Graphics] FullScreen = \(profile.launchFullscreen ? "True" : "False")",
                "[Graphics] InternalResolution = \(profile.internalResolutionScale.rawValue)x",
                "[Graphics] VSync = \(profile.vsyncEnabled ? "True" : "False")",
                "[Graphics] DisplayStretch = \(profile.aspectRatio == .widescreen16x9 ? "True" : "False")"
            ]
        )
    }

    private func azaharSpec(profile: EmulatorPresetProfile) -> TargetSpec {
        let azaharINI = homeDirectory.appendingPathComponent("Library/Application Support/Azahar/config/qt-config.ini")
        let fullscreenValue = profile.launchFullscreen ? "true" : "false"
        let vsyncValue = profile.vsyncEnabled ? "true" : "false"
        let scaleValue = String(profile.internalResolutionScale.rawValue)
        let updates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "UI", key: "fullscreen", value: fullscreenValue),
            .init(section: "UI", key: "fullscreen\\default", value: "false"),
            .init(section: "Renderer", key: "resolution_factor", value: scaleValue),
            .init(section: "Renderer", key: "resolution_factor\\default", value: "false"),
            .init(section: "Renderer", key: "use_vsync_new", value: vsyncValue),
            .init(section: "Renderer", key: "use_vsync_new\\default", value: "false")
        ]
        return TargetSpec(
            emulatorID: "azahar",
            emulatorName: "Azahar",
            fileURL: azaharINI,
            payload: .ini(updates),
            summaryItems: [
                "[UI] fullscreen = \(fullscreenValue)",
                "[Renderer] resolution_factor = \(scaleValue)x",
                "[Renderer] use_vsync_new = \(vsyncValue)"
            ]
        )
    }

    private func flycastSpec(profile: EmulatorPresetProfile) -> TargetSpec {
        let flycastCFG = homeDirectory.appendingPathComponent("Library/Application Support/Flycast/emu.cfg")
        let fullscreenValue = profile.launchFullscreen ? "yes" : "no"
        let resolutionHeight = String(profile.internalResolutionScale.rawValue * 480)
        let widescreenValue = profile.aspectRatio == .widescreen16x9 ? "yes" : "no"
        let vsyncValue = profile.vsyncEnabled ? "yes" : "no"
        let updates: [INIConfigPatcher.SectionUpdate] = [
            .init(section: "window", key: "fullscreen", value: fullscreenValue),
            .init(section: "config", key: "rend.Resolution", value: resolutionHeight),
            .init(section: "config", key: "rend.WideScreen", value: widescreenValue),
            .init(section: "config", key: "rend.UseVsync", value: vsyncValue)
        ]
        return TargetSpec(
            emulatorID: "flycast",
            emulatorName: "Flycast",
            fileURL: flycastCFG,
            payload: .ini(updates),
            summaryItems: [
                "[window] fullscreen = \(fullscreenValue)",
                "[config] rend.Resolution = \(resolutionHeight)",
                "[config] rend.WideScreen = \(widescreenValue)",
                "[config] rend.UseVsync = \(vsyncValue)"
            ]
        )
    }

    // MARK: - RetroArch Per-Core / Per-Game Override Files (`--appendconfig`)

    public func retroArchOverridesDirectory() -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/CartridgeBay/retroarch_overrides", isDirectory: true)
    }

    public func retroArchOverrideURL(forKey key: String) -> URL {
        let safeKey = Self.sanitizeOverrideKey(key)
        return retroArchOverridesDirectory()
            .appendingPathComponent("\(safeKey).cfg", isDirectory: false)
    }

    @discardableResult
    public func writeRetroArchOverride(profile: EmulatorPresetProfile, forKey key: String) throws -> URL {
        let fileURL = retroArchOverrideURL(forKey: key)
        let parentDir = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }
        let spec = retroArchSpec(profile: profile)
        guard case .retroArch(let updates) = spec.payload else {
            return fileURL
        }
        let patched = RetroArchConfigPatcher.patch(content: "", updates: updates)
        try Data(patched.utf8).write(to: fileURL, options: .atomic)
        return fileURL
    }

    public func removeRetroArchOverride(forKey key: String) {
        let fileURL = retroArchOverrideURL(forKey: key)
        if fileManager.fileExists(atPath: fileURL.path) {
            try? fileManager.removeItem(at: fileURL)
        }
    }

    public func existingRetroArchOverrideURL(for target: EmulatorCoreTarget, gameID: String?) -> URL? {
        if let gameID, !gameID.isEmpty {
            let gameURL = retroArchOverrideURL(forKey: "game:\(gameID)")
            if fileManager.fileExists(atPath: gameURL.path) {
                return gameURL
            }
        }
        let coreURL = retroArchOverrideURL(forKey: target.id)
        if fileManager.fileExists(atPath: coreURL.path) {
            return coreURL
        }
        return nil
    }

    private static func sanitizeOverrideKey(_ key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        return key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
            .reduce(into: "") { $0.append($1) }
    }
}

/// Identifies the concrete emulator or RetroArch libretro core targeted by an `EmulatorCommand`.
public struct EmulatorCoreTarget: Sendable, Equatable, Identifiable {
    public let id: String
    public let emulatorID: String
    public let displayName: String
    public let coreFilename: String?
    public let isRetroArchCore: Bool

    public var supportsConfigSync: Bool {
        isRetroArchCore || EmulatorConfigSyncService.supportedEmulatorIDs.contains(emulatorID)
    }

    public init(
        id: String,
        emulatorID: String,
        displayName: String,
        coreFilename: String? = nil,
        isRetroArchCore: Bool = false
    ) {
        self.id = id
        self.emulatorID = emulatorID
        self.displayName = displayName
        self.coreFilename = coreFilename
        self.isRetroArchCore = isRetroArchCore
    }

    public static func resolve(from command: EmulatorCommand) -> EmulatorCoreTarget {
        if command.isRetroArchCore {
            let coreFile = extractRetroArchCoreFilename(from: command.template)
            let stem = coreFile?
                .replacingOccurrences(of: "_libretro.dylib", with: "")
                .replacingOccurrences(of: ".dylib", with: "")
                ?? command.label.lowercased().replacingOccurrences(of: " ", with: "_")
            return EmulatorCoreTarget(
                id: "core:\(stem)",
                emulatorID: "retroarch",
                displayName: "RetroArch · \(command.label)",
                coreFilename: coreFile,
                isRetroArchCore: true
            )
        }

        let emulatorID = extractStandaloneEmulatorID(from: command.template, fallbackLabel: command.label)
        return EmulatorCoreTarget(
            id: "emulator:\(emulatorID)",
            emulatorID: emulatorID,
            displayName: command.label,
            coreFilename: nil,
            isRetroArchCore: false
        )
    }

    private static func extractRetroArchCoreFilename(from template: String) -> String? {
        for token in template.split(whereSeparator: \.isWhitespace) {
            let cleaned = token.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if cleaned.lowercased().hasSuffix(".dylib") {
                return URL(fileURLWithPath: cleaned).lastPathComponent
            }
        }
        return nil
    }

    private static func extractStandaloneEmulatorID(from template: String, fallbackLabel: String) -> String {
        let upper = template.uppercased()
        let mappings: [(token: String, id: String)] = [
            ("%EMULATOR_DOLPHIN%", "dolphin"),
            ("%EMULATOR_PCSX2%", "pcsx2"),
            ("%EMULATOR_DUCKSTATION%", "duckstation"),
            ("%EMULATOR_PPSSPP%", "ppsspp"),
            ("%EMULATOR_AZAHAR%", "azahar"),
            ("%EMULATOR_LIME3DS%", "azahar"),
            ("%EMULATOR_CITRA%", "azahar"),
            ("%EMULATOR_FLYCAST%", "flycast"),
            ("%EMULATOR_RPCS3%", "rpcs3"),
            ("%EMULATOR_RYUJINX%", "ryujinx"),
            ("%EMULATOR_CEMU%", "cemu"),
            ("%EMULATOR_MELONDS%", "melonds"),
            ("%EMULATOR_MGBA%", "mgba"),
            ("%EMULATOR_SCUMMVM%", "scummvm"),
            ("%EMULATOR_DOSBOX", "dosbox-staging"),
            ("%EMULATOR_XEMU%", "xemu")
        ]
        for mapping in mappings where upper.contains(mapping.token) {
            return mapping.id
        }
        return fallbackLabel.lowercased().replacingOccurrences(of: " ", with: "-")
    }
}

/// Persisted per-core and per-game graphics overrides stored alongside `emulator_presets.json`.
public struct EmulatorCoreOverrideStore: Sendable, Codable, Equatable {
    public var coreOverrides: [String: EmulatorPresetProfile]
    public var gameOverrides: [String: EmulatorPresetProfile]

    public init(
        coreOverrides: [String: EmulatorPresetProfile] = [:],
        gameOverrides: [String: EmulatorPresetProfile] = [:]
    ) {
        self.coreOverrides = coreOverrides
        self.gameOverrides = gameOverrides
    }

    public static func defaultConfigURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("CartridgeBay", isDirectory: true)
            .appendingPathComponent("core_overrides.json", isDirectory: false)
    }

    public static func load(from url: URL = defaultConfigURL()) -> EmulatorCoreOverrideStore {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(EmulatorCoreOverrideStore.self, from: data) else {
            return EmulatorCoreOverrideStore()
        }
        return decoded
    }

    public func save(to url: URL = defaultConfigURL(), fileManager: FileManager = .default) throws {
        let parent = url.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    public func effectiveProfile(
        for target: EmulatorCoreTarget,
        gameID: String?,
        globalProfile: EmulatorPresetProfile
    ) -> EmulatorPresetProfile {
        if let gameID, let gameOverride = gameOverrides[gameID] {
            return gameOverride
        }
        if let coreOverride = coreOverrides[target.id] {
            return coreOverride
        }
        return globalProfile
    }

    public func hasOverride(for target: EmulatorCoreTarget, gameID: String?) -> Bool {
        if let gameID, gameOverrides[gameID] != nil {
            return true
        }
        return coreOverrides[target.id] != nil
    }
}
