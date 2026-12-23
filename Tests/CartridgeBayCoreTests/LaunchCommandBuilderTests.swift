import Foundation
import XCTest
@testable import CartridgeBayCore

final class LaunchCommandBuilderTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
    private var paths: ESDEPaths {
        ESDEPaths(
            esdeDataDirectory: home.appendingPathComponent("ES-DE"),
            romsDirectory: home.appendingPathComponent("ROMs"),
            mediaDirectory: home.appendingPathComponent("ES-DE/downloaded_media")
        )
    }

    func testBuildsRetroArchCommandWithAppBundleAndCoreAndSpaces() throws {
        let existingFiles: Set<String> = [
            "/Applications/RetroArch.app",
            "/Applications/RetroArch.app/Contents/MacOS/RetroArch",
            "/Users/tester/Library/Application Support/RetroArch/cores/snes9x_libretro.dylib"
        ]
        let existingDirs: Set<String> = [
            "/Applications/RetroArch.app"
        ]

        let builder = LaunchCommandBuilder(
            homeDirectory: home,
            searchPaths: [],
            fileExists: { existingFiles.contains($0) },
            isDirectory: { existingDirs.contains($0) }
        )

        let system = GameSystem(
            name: "snes",
            fullName: "Super Nintendo",
            romDirectory: paths.romsDirectory.appendingPathComponent("snes"),
            extensions: [".sfc"],
            commands: [
                EmulatorCommand(
                    label: "RetroArch Snes9x",
                    template: "%ENABLESHORTCUTS% %STARTDIR%=%EMUDIR% %EMULATOR_RETROARCH% -L %CORE_RETROARCH%/snes9x_libretro.dylib %ROM%"
                )
            ]
        )

        let game = GameEntry(
            systemName: "snes",
            romURL: paths.romsDirectory.appendingPathComponent("snes/My Space Game.sfc"),
            relativePath: "My Space Game.sfc",
            name: "My Space Game"
        )

        let command = try builder.build(
            for: game,
            system: system,
            findRules: ESFindRulesParser.builtInFallbackRules(),
            paths: paths
        )

        XCTAssertEqual(command.executableURL.path, "/Applications/RetroArch.app/Contents/MacOS/RetroArch")
        XCTAssertEqual(command.workingDirectoryURL?.path, "/Applications/RetroArch.app/Contents/MacOS")
        XCTAssertEqual(
            command.arguments,
            [
                "-L",
                "/Users/tester/Library/Application Support/RetroArch/cores/snes9x_libretro.dylib",
                "/Users/tester/ROMs/snes/My Space Game.sfc"
            ]
        )
        XCTAssertEqual(command.emulatorLabel, "RetroArch Snes9x")
    }

    func testThrowsWhenEmulatorMissing() {
        let builder = LaunchCommandBuilder(
            homeDirectory: home,
            searchPaths: [],
            fileExists: { _ in false },
            isDirectory: { _ in false }
        )

        let system = GameSystem(
            name: "gc",
            fullName: "GameCube",
            romDirectory: paths.romsDirectory.appendingPathComponent("gc"),
            extensions: [".rvz"],
            commands: [EmulatorCommand(label: "Dolphin", template: "%EMULATOR_DOLPHIN% -b -e %ROM%")]
        )
        let game = GameEntry(
            systemName: "gc",
            romURL: paths.romsDirectory.appendingPathComponent("gc/Sample.rvz"),
            relativePath: "Sample.rvz",
            name: "Sample"
        )

        XCTAssertThrowsError(
            try builder.build(
                for: game,
                system: system,
                findRules: ESFindRulesParser.builtInFallbackRules(),
                paths: paths
            )
        ) { error in
            guard case LaunchCommandError.emulatorNotFound(let placeholder, _) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(placeholder, "%EMULATOR_DOLPHIN%")
        }
    }

    func testThrowsWhenCoreMissing() {
        let existingFiles: Set<String> = [
            "/Applications/RetroArch.app",
            "/Applications/RetroArch.app/Contents/MacOS/RetroArch"
        ]
        let existingDirs: Set<String> = ["/Applications/RetroArch.app"]

        let builder = LaunchCommandBuilder(
            homeDirectory: home,
            searchPaths: [],
            fileExists: { existingFiles.contains($0) },
            isDirectory: { existingDirs.contains($0) }
        )

        let system = GameSystem(
            name: "gba",
            fullName: "Game Boy Advance",
            romDirectory: paths.romsDirectory.appendingPathComponent("gba"),
            extensions: [".gba"],
            commands: [EmulatorCommand(label: "mGBA", template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mgba_libretro.dylib %ROM%")]
        )
        let game = GameEntry(
            systemName: "gba",
            romURL: paths.romsDirectory.appendingPathComponent("gba/Test.gba"),
            relativePath: "Test.gba",
            name: "Test"
        )

        XCTAssertThrowsError(
            try builder.build(
                for: game,
                system: system,
                findRules: ESFindRulesParser.builtInFallbackRules(),
                paths: paths
            )
        ) { error in
            guard case LaunchCommandError.coreNotFound(let placeholder, let coreName, _) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(placeholder, "%CORE_RETROARCH%")
            XCTAssertEqual(coreName, "mgba_libretro.dylib")
        }
    }

    func testTokenizesQuotesAndEscapes() {
        let builder = LaunchCommandBuilder(homeDirectory: home)
        let tokens = builder.tokenize(#""/Applications/My Emu.app" --flag="hello world" 'single quoted' plain\ arg"#)
        XCTAssertEqual(
            tokens,
            ["/Applications/My Emu.app", "--flag=hello world", "single quoted", "plain arg"]
        )
    }

    func testStripsInjectDirectiveAndExpandsEmuDirInArguments() throws {
        let existingFiles: Set<String> = [
            "/Applications/DuckStation.app",
            "/Applications/DuckStation.app/Contents/MacOS/DuckStation"
        ]
        let existingDirs: Set<String> = ["/Applications/DuckStation.app"]

        let builder = LaunchCommandBuilder(
            homeDirectory: home,
            searchPaths: [],
            fileExists: { existingFiles.contains($0) },
            isDirectory: { existingDirs.contains($0) }
        )

        let system = GameSystem(
            name: "psx",
            fullName: "PlayStation",
            romDirectory: paths.romsDirectory.appendingPathComponent("psx"),
            extensions: [".chd"],
            commands: [
                EmulatorCommand(
                    label: "DuckStation",
                    template: "%INJECT%=%BASENAME%.esprefix %EMULATOR_DUCKSTATION% -cfg %EMUDIR%/custom.ini %ROM%"
                )
            ]
        )
        let game = GameEntry(
            systemName: "psx",
            romURL: paths.romsDirectory.appendingPathComponent("psx/Echo.chd"),
            relativePath: "Echo.chd",
            name: "Echo"
        )

        let command = try builder.build(
            for: game,
            system: system,
            findRules: ESFindRulesParser.builtInFallbackRules(),
            paths: paths
        )

        XCTAssertEqual(command.executableURL.path, "/Applications/DuckStation.app/Contents/MacOS/DuckStation")
        XCTAssertEqual(
            command.arguments,
            ["-cfg", "/Applications/DuckStation.app/Contents/MacOS/custom.ini", "/Users/tester/ROMs/psx/Echo.chd"]
        )
    }

    func testFallsBackToAlternativeCommandWhenPreferredCoreMissing() throws {
        let existingFiles: Set<String> = [
            "/Applications/RetroArch.app",
            "/Applications/RetroArch.app/Contents/MacOS/RetroArch",
            "/Users/tester/Library/Application Support/RetroArch/cores/fceumm_libretro.dylib"
        ]
        let existingDirs: Set<String> = ["/Applications/RetroArch.app"]

        let builder = LaunchCommandBuilder(
            homeDirectory: home,
            searchPaths: [],
            fileExists: { existingFiles.contains($0) },
            isDirectory: { existingDirs.contains($0) }
        )

        let system = GameSystem(
            name: "nes",
            fullName: "NES",
            romDirectory: paths.romsDirectory.appendingPathComponent("nes"),
            extensions: [".nes"],
            commands: [
                EmulatorCommand(
                    label: "RetroArch Mesen",
                    template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mesen_libretro.dylib %ROM%"
                ),
                EmulatorCommand(
                    label: "RetroArch FCEUmm",
                    template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/fceumm_libretro.dylib %ROM%"
                )
            ]
        )
        let game = GameEntry(
            systemName: "nes",
            romURL: paths.romsDirectory.appendingPathComponent("nes/Sample.nes"),
            relativePath: "Sample.nes",
            name: "Sample"
        )

        let command = try builder.build(
            for: game,
            system: system,
            findRules: ESFindRulesParser.builtInFallbackRules(),
            paths: paths
        )

        XCTAssertEqual(command.emulatorLabel, "RetroArch FCEUmm")
        XCTAssertEqual(command.fallbackFromLabel, "RetroArch Mesen")
        XCTAssertEqual(
            command.arguments,
            [
                "-L",
                "/Users/tester/Library/Application Support/RetroArch/cores/fceumm_libretro.dylib",
                "/Users/tester/ROMs/nes/Sample.nes"
            ]
        )
    }

    func testRetroArchCoreDownloaderValidationAndURL() {
        XCTAssertTrue(RetroArchCoreDownloader.isValidCoreFilename("snes9x_libretro.dylib"))
        XCTAssertFalse(RetroArchCoreDownloader.isValidCoreFilename("../evil_libretro.dylib"))
        XCTAssertFalse(RetroArchCoreDownloader.isValidCoreFilename("snes9x.dylib"))
        XCTAssertFalse(RetroArchCoreDownloader.isValidCoreFilename("_libretro.dylib"))

        let url = RetroArchCoreDownloader.downloadURL(coreFilename: "snes9x_libretro.dylib", architecture: "arm64")
        XCTAssertEqual(
            url?.absoluteString,
            "https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/snes9x_libretro.dylib.zip"
        )
        XCTAssertNil(RetroArchCoreDownloader.downloadURL(coreFilename: "../bad_libretro.dylib", architecture: "arm64"))
    }
}
