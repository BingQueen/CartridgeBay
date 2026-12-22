import Foundation
import XCTest
@testable import RetroMacCore

final class ESDESettingsParserTests: XCTestCase {
    func testParsesRootlessESDESettingsXML() throws {
        let xml = """
        <?xml version="1.0"?>
        <bool name="CheckForUpdates" value="true" />
        <string name="ROMDirectory" value="~/MyGames/ROMs" />
        <string name="MediaDirectory" value="/Volumes/Arcade/media" />
        <string name="AlternativeEmulator_snes" value="Snes9x (Standalone)" />
        <int name="MaxVRAM" value="256" />
        """

        let settings = try ESDESettingsParser.parse(xmlString: xml)
        XCTAssertEqual(settings.romDirectoryRaw, "~/MyGames/ROMs")
        XCTAssertEqual(settings.mediaDirectoryRaw, "/Volumes/Arcade/media")
        XCTAssertEqual(settings.alternativeEmulators["snes"], "Snes9x (Standalone)")
    }

    func testMissingKeysFallbackToNil() throws {
        let xml = """
        <?xml version="1.0"?>
        <bool name="ShowHiddenGames" value="false" />
        <string name="ROMDirectory" value="" />
        """

        let settings = try ESDESettingsParser.parse(xmlString: xml)
        XCTAssertNil(settings.romDirectoryRaw)
        XCTAssertNil(settings.mediaDirectoryRaw)
        XCTAssertTrue(settings.alternativeEmulators.isEmpty)
    }

    func testExpandTildePath() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        XCTAssertEqual(
            ESDEPaths.expandTilde(in: "~/ROMs", homeDirectory: home).path,
            "/Users/tester/ROMs"
        )
        XCTAssertEqual(
            ESDEPaths.expandTilde(in: "~", homeDirectory: home).path,
            "/Users/tester"
        )
        XCTAssertEqual(
            ESDEPaths.expandTilde(in: "/Volumes/Games/ROMs", homeDirectory: home).path,
            "/Volumes/Games/ROMs"
        )
    }
}
