import Foundation

public enum AspectRatioPreset: String, Sendable, Codable, CaseIterable, Identifiable {
    case auto
    case classic4x3
    case widescreen16x9

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto:
            return RetroMacL10n.tr("preset.aspect.auto", "自动（机种原生比例）")
        case .classic4x3:
            return RetroMacL10n.tr("preset.aspect.4x3", "4:3 经典比例")
        case .widescreen16x9:
            return RetroMacL10n.tr("preset.aspect.16x9", "16:9 宽屏拉伸")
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
            return RetroMacL10n.tr("preset.scale.1x", "1x 原生分辨率")
        case .hd2x:
            return RetroMacL10n.tr("preset.scale.2x", "2x（约 720p）")
        case .fhd3x:
            return RetroMacL10n.tr("preset.scale.3x", "3x（约 1080p）")
        case .uhd4x:
            return RetroMacL10n.tr("preset.scale.4x", "4x（约 4K）")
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

    public static func defaultConfigURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("RetroMac", isDirectory: true)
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
        configURL.appendingPathExtension("retromac.bak")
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

/// Safely previews, backs up, patches, and restores configuration files across 5 major macOS emulators.
public struct EmulatorConfigSyncService: Sendable {
    public static let supportedEmulatorIDs = ["retroarch", "dolphin", "pcsx2", "duckstation", "ppsspp"]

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

    /// Restores `.retromac.bak` backups for the specified emulators. Returns the number of restored files.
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
            let url = homeDirectory.appendingPathComponent("Library/Application Support/RetroArch/config/retroarch.cfg")
            let aspectIndex: String
            switch profile.aspectRatio {
            case .auto: aspectIndex = "22" // Core provided
            case .classic4x3: aspectIndex = "0"
            case .widescreen16x9: aspectIndex = "1"
            }
            var updates: [(key: String, value: String)] = [
                ("video_fullscreen", profile.launchFullscreen ? "true" : "false"),
                ("video_scale_integer", profile.integerScaling ? "true" : "false"),
                ("video_vsync", profile.vsyncEnabled ? "true" : "false"),
                ("aspect_ratio_index", aspectIndex),
                ("input_autodetect_enable", profile.controllerAutoConfig ? "true" : "false")
            ]
            if profile.controllerAutoConfig {
                updates.append(("input_joypad_driver", "sdl2"))
            }
            specs.append(
                TargetSpec(
                    emulatorID: "retroarch",
                    emulatorName: "RetroArch",
                    fileURL: url,
                    payload: .retroArch(updates),
                    summaryItems: [
                        "video_fullscreen = \(profile.launchFullscreen)",
                        "video_scale_integer = \(profile.integerScaling)",
                        "video_vsync = \(profile.vsyncEnabled)",
                        "aspect_ratio_index = \(aspectIndex)",
                        "input_autodetect_enable = \(profile.controllerAutoConfig)"
                    ]
                )
            )
        }

        if selected.contains("dolphin") {
            let dolphinINI = homeDirectory.appendingPathComponent("Library/Application Support/Dolphin/Config/Dolphin.ini")
            let dolphinUpdates: [INIConfigPatcher.SectionUpdate] = [
                .init(section: "Display", key: "Fullscreen", value: profile.launchFullscreen ? "True" : "False")
            ]
            specs.append(
                TargetSpec(
                    emulatorID: "dolphin",
                    emulatorName: "Dolphin",
                    fileURL: dolphinINI,
                    payload: .ini(dolphinUpdates),
                    summaryItems: ["[Display] Fullscreen = \(profile.launchFullscreen ? "True" : "False")"]
                )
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
            specs.append(
                TargetSpec(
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
            )
        }

        if selected.contains("pcsx2") {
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
            specs.append(
                TargetSpec(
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
            )
        }

        if selected.contains("duckstation") {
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
            specs.append(
                TargetSpec(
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
            )
        }

        if selected.contains("ppsspp") {
            let ppssppINI = homeDirectory.appendingPathComponent(".config/ppsspp/PSP/SYSTEM/ppsspp.ini")
            let updates: [INIConfigPatcher.SectionUpdate] = [
                .init(section: "Graphics", key: "FullScreen", value: profile.launchFullscreen ? "True" : "False"),
                .init(section: "Graphics", key: "InternalResolution", value: String(profile.internalResolutionScale.rawValue)),
                .init(section: "Graphics", key: "VSync", value: profile.vsyncEnabled ? "True" : "False"),
                .init(section: "Graphics", key: "DisplayStretch", value: profile.aspectRatio == .widescreen16x9 ? "True" : "False")
            ]
            specs.append(
                TargetSpec(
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
            )
        }

        return specs
    }
}
