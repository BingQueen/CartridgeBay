import Foundation
import XCTest
@testable import CartridgeBayCore

final class ESSystemsAndFindRulesTests: XCTestCase {
    func testParsesSystemsWithMultipleCommandsAndLowercasedExtensions() throws {
        let xml = """
        <?xml version="1.0"?>
        <systemList>
          <system>
            <name>snes</name>
            <fullname>Super Nintendo</fullname>
            <path>%ROMPATH%/snes</path>
            <extension>.SFC .smc .ZIP</extension>
            <command label="RetroArch Snes9x">%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/snes9x_libretro.dylib %ROM%</command>
            <command label="Snes9x (Standalone)">%EMULATOR_SNES9X% %ROM%</command>
            <platform>snes</platform>
            <theme>snes</theme>
          </system>
        </systemList>
        """

        let romsRoot = URL(fileURLWithPath: "/Users/tester/ROMs", isDirectory: true)
        let systems = try ESSystemsParser.parse(data: Data(xml.utf8), romsDirectory: romsRoot)

        XCTAssertEqual(systems.count, 1)
        let snes = systems[0]
        XCTAssertEqual(snes.name, "snes")
        XCTAssertEqual(snes.fullName, "Super Nintendo")
        XCTAssertEqual(snes.romDirectory.path, "/Users/tester/ROMs/snes")
        XCTAssertEqual(snes.extensions, Set([".sfc", ".smc", ".zip"]))
        XCTAssertEqual(snes.commands.count, 2)
        XCTAssertEqual(snes.defaultCommand()?.label, "RetroArch Snes9x")
        XCTAssertEqual(snes.defaultCommand(preferredLabel: "Snes9x (Standalone)")?.label, "Snes9x (Standalone)")
    }

    func testParsesFindRulesAndMergesOverrides() throws {
        let baseXML = """
        <?xml version="1.0"?>
        <ruleList>
          <emulator name="RETROARCH">
            <rule type="staticpath">
              <entry>/Applications/RetroArch.app</entry>
            </rule>
          </emulator>
          <core name="RETROARCH">
            <rule type="corepath">
              <entry>~/Library/Application Support/RetroArch/cores</entry>
            </rule>
          </core>
        </ruleList>
        """

        let overrideXML = """
        <?xml version="1.0"?>
        <ruleList>
          <emulator name="RETROARCH">
            <rule type="staticpath">
              <entry>/Custom/RetroArch.app</entry>
            </rule>
          </emulator>
          <emulator name="DOLPHIN">
            <rule type="staticpath">
              <entry>/Applications/Dolphin.app</entry>
            </rule>
          </emulator>
        </ruleList>
        """

        let base = try ESFindRulesParser.parse(data: Data(baseXML.utf8))
        let override = try ESFindRulesParser.parse(data: Data(overrideXML.utf8))
        let merged = base.merging(override: override)

        XCTAssertEqual(merged.emulatorRules(named: "retroarch").first?.entries, ["/Custom/RetroArch.app"])
        XCTAssertEqual(merged.emulatorRules(named: "DOLPHIN").first?.entries, ["/Applications/Dolphin.app"])
        XCTAssertEqual(merged.coreRules(named: "RETROARCH").first?.type, .corepath)
    }

    func testLoadSystemsMergesBundledAndCustomOverrides() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-systems-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let esdeData = tempRoot.appendingPathComponent("ES-DE", isDirectory: true)
        let customDir = esdeData.appendingPathComponent("custom_systems", isDirectory: true)
        let esdeApp = tempRoot.appendingPathComponent("ES-DE.app", isDirectory: true)
        let bundledDir = esdeApp
            .appendingPathComponent("Contents/Resources/systems/macos", isDirectory: true)
        let romsDir = tempRoot.appendingPathComponent("ROMs", isDirectory: true)

        try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bundledDir, withIntermediateDirectories: true)

        let bundledXML = """
        <?xml version="1.0"?>
        <systemList>
          <system>
            <name>snes</name>
            <fullname>Super Nintendo</fullname>
            <path>%ROMPATH%/snes</path>
            <extension>.sfc</extension>
            <command label="Default">%EMULATOR_RETROARCH% %ROM%</command>
          </system>
        </systemList>
        """
        let customXML = """
        <?xml version="1.0"?>
        <systemList>
          <system>
            <name>snes</name>
            <fullname>Super Famicom (Custom)</fullname>
            <path>%ROMPATH%/sfc</path>
            <extension>.sfc .smc</extension>
            <command label="Custom Snes9x">%EMULATOR_SNES9X% %ROM%</command>
          </system>
          <system>
            <name>homebrew</name>
            <fullname>Homebrew</fullname>
            <path>%ROMPATH%/homebrew</path>
            <extension>.rom</extension>
            <command label="Custom">%EMULATOR_RETROARCH% %ROM%</command>
          </system>
        </systemList>
        """

        try Data(bundledXML.utf8).write(to: bundledDir.appendingPathComponent("es_systems.xml"))
        try Data(customXML.utf8).write(to: customDir.appendingPathComponent("es_systems.xml"))

        let paths = ESDEPaths(
            esdeDataDirectory: esdeData,
            romsDirectory: romsDir,
            mediaDirectory: esdeData.appendingPathComponent("downloaded_media"),
            esdeAppURL: esdeApp
        )

        let loaded = ESSystemsParser.loadSystems(paths: paths)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].fullName, "Super Famicom (Custom)")
        XCTAssertEqual(loaded[0].commands.first?.label, "Custom Snes9x")
        XCTAssertEqual(loaded[1].name, "homebrew")
    }

    func testBuiltInFallbackCoversFifteenEmulatorsAndTwentyTwoSystems() {
        let rules = ESFindRulesParser.builtInFallbackRules()
        let expectedEmulators = [
            "RETROARCH", "DOLPHIN", "PCSX2", "PPSSPP", "DUCKSTATION", "SNES9X",
            "RPCS3", "CEMU", "AZAHAR", "MELONDS", "MGBA", "FLYCAST", "XEMU", "ARES", "VITA3K"
        ]
        for emu in expectedEmulators {
            XCTAssertFalse(rules.emulatorRules(named: emu).isEmpty, "Missing fallback find rule for \(emu)")
        }

        let romsRoot = URL(fileURLWithPath: "/Users/tester/ROMs", isDirectory: true)
        let systems = ESSystemsParser.builtInFallbackSystems(romsDirectory: romsRoot)
        XCTAssertEqual(systems.count, 22)
        let systemNames = Set(systems.map(\.name))
        XCTAssertTrue(systemNames.contains("saturn"))
        XCTAssertTrue(systemNames.contains("pcengine"))
        for system in systems {
            XCTAssertFalse(system.commands.isEmpty, "System \(system.name) must have at least one launch command")
        }
    }

    func testBundledSystemsDirectoryPrefersOfficialDoubleResourcesPath() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-bundled-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let esdeApp = tempRoot.appendingPathComponent("ES-DE.app", isDirectory: true)
        let officialDir = esdeApp.appendingPathComponent("Contents/Resources/resources/systems/macos", isDirectory: true)
        let legacyDir = esdeApp.appendingPathComponent("Contents/Resources/systems/macos", isDirectory: true)

        let paths = ESDEPaths(
            esdeDataDirectory: tempRoot.appendingPathComponent("ES-DE"),
            romsDirectory: tempRoot.appendingPathComponent("ROMs"),
            mediaDirectory: tempRoot.appendingPathComponent("ES-DE/downloaded_media"),
            esdeAppURL: esdeApp
        )

        // When neither exists, defaults to official layout
        XCTAssertEqual(paths.bundledSystemsDirectory, officialDir.standardizedFileURL)

        // When only legacy layout exists, falls back to legacy
        try fm.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        try Data("<systemList />".utf8).write(to: legacyDir.appendingPathComponent("es_systems.xml"))
        XCTAssertEqual(paths.bundledSystemsDirectory, legacyDir.standardizedFileURL)

        // When official layout also exists, prefers official
        try fm.createDirectory(at: officialDir, withIntermediateDirectories: true)
        try Data("<systemList />".utf8).write(to: officialDir.appendingPathComponent("es_systems.xml"))
        XCTAssertEqual(paths.bundledSystemsDirectory, officialDir.standardizedFileURL)
    }
}
