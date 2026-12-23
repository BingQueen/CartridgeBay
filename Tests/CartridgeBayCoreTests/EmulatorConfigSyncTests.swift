import Foundation
import XCTest
@testable import CartridgeBayCore

final class EmulatorConfigSyncTests: XCTestCase {
    func testRetroArchConfigPatcherPreservesCommentsAndUpdatesInPlace() {
        let original = """
        # RetroArch user config
        video_fullscreen = "false"
        custom_shader_enable = "true"
        video_vsync = "false"
        """

        let patched = RetroArchConfigPatcher.patch(content: original, updates: [
            ("video_fullscreen", "true"),
            ("video_vsync", "true"),
            ("aspect_ratio_index", "22")
        ])

        XCTAssertTrue(patched.contains("# RetroArch user config"))
        XCTAssertTrue(patched.contains(#"custom_shader_enable = "true""#))
        XCTAssertTrue(patched.contains(#"video_fullscreen = "true""#))
        XCTAssertTrue(patched.contains(#"video_vsync = "true""#))
        XCTAssertTrue(patched.contains(#"aspect_ratio_index = "22""#))
        XCTAssertFalse(patched.contains(#"video_fullscreen = "false""#))
    }

    func testINIConfigPatcherUpdatesSectionsAndAppendsMissingSection() {
        let original = """
        # PCSX2 settings
        [UI]
        StartFullscreen = false
        Theme = Dark

        [Other]
        KeepMe = yes
        """

        let patched = INIConfigPatcher.patch(content: original, updates: [
            .init(section: "UI", key: "StartFullscreen", value: "true"),
            .init(section: "UI", key: "ConfirmShutdown", value: "false"),
            .init(section: "EmuCore/GS", key: "upscale_multiplier", value: "3")
        ])

        XCTAssertTrue(patched.contains("# PCSX2 settings"))
        XCTAssertTrue(patched.contains("StartFullscreen = true"))
        XCTAssertTrue(patched.contains("ConfirmShutdown = false"))
        XCTAssertTrue(patched.contains("Theme = Dark"))
        XCTAssertTrue(patched.contains("KeepMe = yes"))
        XCTAssertTrue(patched.contains("[EmuCore/GS]"))
        XCTAssertTrue(patched.contains("upscale_multiplier = 3"))
    }

    func testSyncServiceBacksUpWritesAndRestoresAllSevenEmulators() throws {
        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-sync-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: fakeHome) }

        // Pre-seed RetroArch config to verify backup + restore
        let retroCfgURL = fakeHome.appendingPathComponent("Library/Application Support/RetroArch/config/retroarch.cfg")
        try fm.createDirectory(at: retroCfgURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let initialRetroCfg = "# original\nvideo_fullscreen = \"false\"\ncustom_option = \"keep\"\n"
        try Data(initialRetroCfg.utf8).write(to: retroCfgURL)

        let service = EmulatorConfigSyncService(homeDirectory: fakeHome, fileManager: fm)
        let profile = EmulatorPresetProfile(
            launchFullscreen: true,
            aspectRatio: .classic4x3,
            integerScaling: true,
            internalResolutionScale: .uhd4x,
            vsyncEnabled: true,
            controllerAutoConfig: true
        )

        let plans = service.buildPlans(profile: profile)
        XCTAssertEqual(plans.count, 8) // RetroArch, Dolphin (x2), PCSX2, DuckStation, PPSSPP, Azahar, Flycast

        let outcome = service.apply(profile: profile)
        XCTAssertTrue(outcome.failures.isEmpty)
        XCTAssertEqual(outcome.updatedFiles.count, 8)
        XCTAssertEqual(outcome.backedUpFiles.count, 1) // Only RetroArch existed beforehand

        let retroAfter = try String(contentsOf: retroCfgURL, encoding: .utf8)
        XCTAssertTrue(retroAfter.contains(#"video_fullscreen = "true""#))
        XCTAssertTrue(retroAfter.contains(#"video_scale_integer = "true""#))
        XCTAssertTrue(retroAfter.contains(#"custom_option = "keep""#))

        let pcsx2URL = fakeHome.appendingPathComponent("Library/Application Support/PCSX2/inis/PCSX2.ini")
        let pcsx2Text = try String(contentsOf: pcsx2URL, encoding: .utf8)
        XCTAssertTrue(pcsx2Text.contains("upscale_multiplier = 4"))
        XCTAssertTrue(pcsx2Text.contains("AspectRatio = 4:3"))
        XCTAssertTrue(pcsx2Text.contains("VsyncEnable = 1"))

        let ppssppURL = fakeHome.appendingPathComponent(".config/ppsspp/PSP/SYSTEM/ppsspp.ini")
        let ppssppText = try String(contentsOf: ppssppURL, encoding: .utf8)
        XCTAssertTrue(ppssppText.contains("FullScreen = True"))
        XCTAssertTrue(ppssppText.contains("InternalResolution = 4"))

        let azaharURL = fakeHome.appendingPathComponent("Library/Application Support/Azahar/config/qt-config.ini")
        let azaharText = try String(contentsOf: azaharURL, encoding: .utf8)
        XCTAssertTrue(azaharText.contains("resolution_factor = 4"))
        XCTAssertTrue(azaharText.contains("fullscreen\\default = false"))
        XCTAssertTrue(azaharText.contains("use_vsync_new = true"))

        let flycastURL = fakeHome.appendingPathComponent("Library/Application Support/Flycast/emu.cfg")
        let flycastText = try String(contentsOf: flycastURL, encoding: .utf8)
        XCTAssertTrue(flycastText.contains("fullscreen = yes"))
        XCTAssertTrue(flycastText.contains("rend.Resolution = 1920"))
        XCTAssertTrue(flycastText.contains("rend.WideScreen = no"))
        XCTAssertTrue(flycastText.contains("rend.UseVsync = yes"))

        // Restore backup restores original retroarch.cfg verbatim
        let restoredCount = service.restoreBackups(for: ["retroarch"])
        XCTAssertEqual(restoredCount, 1)
        let retroRestored = try String(contentsOf: retroCfgURL, encoding: .utf8)
        XCTAssertEqual(retroRestored, initialRetroCfg)
    }

    func testGraphicsQualityTiersAndCoreOverridesResolution() throws {
        XCTAssertEqual(GraphicsQualityTier.retroOriginal.profile.matchingTier, .retroOriginal)
        XCTAssertEqual(GraphicsQualityTier.balancedHD.profile.matchingTier, .balancedHD)
        XCTAssertEqual(GraphicsQualityTier.ultra4K.profile.matchingTier, .ultra4K)

        let raCommand = EmulatorCommand(
            label: "mGBA",
            template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mgba_libretro.dylib %ROM%"
        )
        let raTarget = EmulatorCoreTarget.resolve(from: raCommand)
        XCTAssertEqual(raTarget.id, "core:mgba")
        XCTAssertEqual(raTarget.emulatorID, "retroarch")
        XCTAssertTrue(raTarget.isRetroArchCore)
        XCTAssertTrue(raTarget.supportsConfigSync)

        let duckCommand = EmulatorCommand(
            label: "DuckStation (Standalone)",
            template: "%EMULATOR_DUCKSTATION% -batch %ROM%"
        )
        let duckTarget = EmulatorCoreTarget.resolve(from: duckCommand)
        XCTAssertEqual(duckTarget.id, "emulator:duckstation")
        XCTAssertEqual(duckTarget.emulatorID, "duckstation")
        XCTAssertFalse(duckTarget.isRetroArchCore)
        XCTAssertTrue(duckTarget.supportsConfigSync)

        let fm = FileManager.default
        let fakeHome = fm.temporaryDirectory.appendingPathComponent("CartridgeBayOverrideTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: fakeHome, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: fakeHome) }

        let service = EmulatorConfigSyncService(homeDirectory: fakeHome, fileManager: fm)
        XCTAssertNil(service.existingRetroArchOverrideURL(for: raTarget, gameID: "gba::mario.gba"))

        let coreURL = try service.writeRetroArchOverride(profile: GraphicsQualityTier.retroOriginal.profile, forKey: raTarget.id)
        XCTAssertEqual(service.existingRetroArchOverrideURL(for: raTarget, gameID: "gba::mario.gba"), coreURL)

        let gameURL = try service.writeRetroArchOverride(profile: GraphicsQualityTier.ultra4K.profile, forKey: "game:gba::mario.gba")
        XCTAssertEqual(service.existingRetroArchOverrideURL(for: raTarget, gameID: "gba::mario.gba"), gameURL)

        service.removeRetroArchOverride(forKey: "game:gba::mario.gba")
        XCTAssertEqual(service.existingRetroArchOverrideURL(for: raTarget, gameID: "gba::mario.gba"), coreURL)
    }
}
