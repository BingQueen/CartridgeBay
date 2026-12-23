import Foundation
import XCTest
@testable import CartridgeBayCore

final class LocalizationTests: XCTestCase {
    func testFallbackReturnedWhenKeyMissing() {
        let localizer = CartridgeBayL10n(language: .system, rootBundle: .main)
        XCTAssertEqual(localizer.string("nonexistent.sample.key", fallback: "Fallback Text"), "Fallback Text")
    }

    func testLoadsLocalizedStringsFromSyntheticLprojBundle() throws {
        let fm = FileManager.default
        let rootURL = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-l10n-\(UUID().uuidString).bundle", isDirectory: true)
        defer { try? fm.removeItem(at: rootURL) }

        let jaDir = rootURL.appendingPathComponent("ja.lproj", isDirectory: true)
        let enDir = rootURL.appendingPathComponent("en.lproj", isDirectory: true)
        try fm.createDirectory(at: jaDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: enDir, withIntermediateDirectories: true)

        try Data(#""toolbar.bigPicture" = "ビッグピクチャー";"#.utf8)
            .write(to: jaDir.appendingPathComponent("Localizable.strings"))
        try Data(#""toolbar.bigPicture" = "Big Picture";"#.utf8)
            .write(to: enDir.appendingPathComponent("Localizable.strings"))

        let testBundle = try XCTUnwrap(Bundle(url: rootURL))
        let localizer = CartridgeBayL10n(language: .ja, rootBundle: testBundle)
        XCTAssertEqual(localizer.string("toolbar.bigPicture", fallback: "大屏模式"), "ビッグピクチャー")

        localizer.language = .en
        XCTAssertEqual(localizer.string("toolbar.bigPicture", fallback: "大屏模式"), "Big Picture")
    }

    func testAllFiveLanguagesHaveDistinctBundleCodes() {
        let codes = AppLanguage.allCases.compactMap(\.lprojName)
        XCTAssertEqual(codes, ["zh-Hans", "zh-Hant", "en", "ja", "ko"])
    }
}
