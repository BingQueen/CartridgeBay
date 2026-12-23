import Foundation
import XCTest
@testable import CartridgeBayCore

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

    func testParsesAndUpsertsApplicationLanguage() throws {
        let initial = """
        <?xml version="1.0"?>
        <bool name="CheckForUpdates" value="true" />
        <string name="ApplicationLanguage" value="automatic" />
        <string name="ROMDirectory" value="~/ROMs" />
        """

        let parsed = try ESDESettingsParser.parse(xmlString: initial)
        XCTAssertEqual(parsed.applicationLanguageRaw, "automatic")

        let replaced = ESDESettingsParser.upsertingStringSetting(
            in: initial,
            name: "ApplicationLanguage",
            value: "zh_CN"
        )
        let reparsed = try ESDESettingsParser.parse(xmlString: replaced)
        XCTAssertEqual(reparsed.applicationLanguageRaw, "zh_CN")
        XCTAssertEqual(reparsed.romDirectoryRaw, "~/ROMs")
        XCTAssertTrue(replaced.contains(#"<bool name="CheckForUpdates" value="true" />"#))

        let appended = ESDESettingsParser.upsertingStringSetting(
            in: "<string name=\"ROMDirectory\" value=\"~/ROMs\" />",
            name: "ApplicationLanguage",
            value: "ja_JP"
        )
        XCTAssertEqual(try ESDESettingsParser.parse(xmlString: appended).applicationLanguageRaw, "ja_JP")

        let fromEmpty = ESDESettingsParser.upsertingStringSetting(
            in: "",
            name: "ApplicationLanguage",
            value: "ko_KR"
        )
        XCTAssertEqual(try ESDESettingsParser.parse(xmlString: fromEmpty).applicationLanguageRaw, "ko_KR")
    }

    func testUpsertStringSettingWritesFileAndCreatesParentDir() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-esde-settings-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let settingsURL = tempRoot.appendingPathComponent("settings/es_settings.xml")
        try ESDESettingsParser.upsertStringSetting(name: "ApplicationLanguage", value: "zh_CN", at: settingsURL, fileManager: fm)
        XCTAssertEqual(try ESDESettingsParser.parse(fileURL: settingsURL).applicationLanguageRaw, "zh_CN")

        try ESDESettingsParser.upsertStringSetting(name: "ApplicationLanguage", value: "zh_TW", at: settingsURL, fileManager: fm)
        XCTAssertEqual(try ESDESettingsParser.parse(fileURL: settingsURL).applicationLanguageRaw, "zh_TW")
    }

    func testESDELanguageCodeMapping() {
        XCTAssertEqual(AppLanguage.zhHans.esdeLanguageCode, "zh_CN")
        XCTAssertEqual(AppLanguage.zhHant.esdeLanguageCode, "zh_TW")
        XCTAssertEqual(AppLanguage.en.esdeLanguageCode, "en_US")
        XCTAssertEqual(AppLanguage.ja.esdeLanguageCode, "ja_JP")
        XCTAssertEqual(AppLanguage.ko.esdeLanguageCode, "ko_KR")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["zh-Hans-CN", "en-US"]), "zh_CN")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["zh-Hant-TW"]), "zh_TW")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["ja-JP"]), "ja_JP")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["ko-KR"]), "ko_KR")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["en-GB"]), "en_US")
        XCTAssertEqual(AppLanguage.esdeLanguageCode(forPreferredLanguages: ["fr-FR"]), "automatic")
    }
}
