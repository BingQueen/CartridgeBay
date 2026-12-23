import Foundation
import XCTest
@testable import CartridgeBayCore

private final class StubHTTPTransport: HTTPTransport, @unchecked Sendable {
    private let handler: (URLRequest) throws -> (Data, HTTPURLResponse)

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try handler(request)
    }
}

final class EmulatorUpdateCheckerTests: XCTestCase {
    func testVersionComparator() {
        XCTAssertTrue(VersionComparator.isNewer(remote: "v1.19.1", thanLocal: "1.19.0"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "v2.2.0", thanLocal: "2.1.99"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "2409", thanLocal: "2407"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "v1.19.1", thanLocal: "1.19.1"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "1.18.0", thanLocal: "1.19.0"))
    }

    func testInspectLocalReadsInfoPlistAndGitHubAssetSelection() async throws {
        let fm = FileManager.default
        let tempApps = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-apps-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempApps) }

        let pcsx2Contents = tempApps.appendingPathComponent("PCSX2.app/Contents", isDirectory: true)
        try fm.createDirectory(at: pcsx2Contents, withIntermediateDirectories: true)
        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>CFBundleShortVersionString</key>
          <string>2.0.2</string>
        </dict>
        </plist>
        """
        try Data(infoPlist.utf8).write(to: pcsx2Contents.appendingPathComponent("Info.plist"))

        let transport = StubHTTPTransport { req in
            let json = """
            {
              "tag_name": "v2.2.0",
              "html_url": "https://github.com/PCSX2/pcsx2/releases/tag/v2.2.0",
              "assets": [
                {
                  "name": "pcsx2-v2.2.0-linux-appimage-x64.AppImage",
                  "browser_download_url": "https://example.com/pcsx2.AppImage"
                },
                {
                  "name": "pcsx2-v2.2.0-windows-x64-Qt.7z",
                  "browser_download_url": "https://example.com/pcsx2.7z"
                },
                {
                  "name": "pcsx2-v2.2.0-macos-Qt.tar.xz",
                  "browser_download_url": "https://example.com/pcsx2-macos.tar.xz"
                }
              ]
            }
            """
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let checker = EmulatorUpdateChecker(
            transport: transport,
            searchDirectories: [tempApps],
            fileManager: fm
        )
        let pcsx2 = try XCTUnwrap(EmulatorCatalog.descriptor(id: "pcsx2"))
        let status = await checker.checkStatus(for: pcsx2)

        XCTAssertEqual(status.installedVersion, "2.0.2")
        XCTAssertEqual(status.latestVersion, "v2.2.0")
        XCTAssertEqual(status.updateState, .updateAvailable)
        XCTAssertEqual(status.directDownloadURL?.absoluteString, "https://example.com/pcsx2-macos.tar.xz")
    }

    func testRetroArchMetalConstructsUniversalDMGURL() async throws {
        let transport = StubHTTPTransport { req in
            let json = """
            {
              "tag_name": "v1.19.1",
              "html_url": "https://github.com/libretro/RetroArch/releases/tag/v1.19.1",
              "assets": []
            }
            """
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-empty-\(UUID().uuidString)", isDirectory: true)
        let checker = EmulatorUpdateChecker(transport: transport, searchDirectories: [emptyDir])
        let retroArch = try XCTUnwrap(EmulatorCatalog.descriptor(id: "retroarch"))
        let status = await checker.checkStatus(for: retroArch)

        XCTAssertEqual(status.updateState, .notInstalled)
        XCTAssertEqual(
            status.directDownloadURL?.absoluteString,
            "https://buildbot.libretro.com/stable/1.19.1/apple/osx/universal/RetroArch_Metal.dmg"
        )
    }

    func testParsesDMGMountPointFromHdiutilPlist() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>system-entities</key>
          <array>
            <dict>
              <key>dev-entry</key>
              <string>/dev/disk5</string>
            </dict>
            <dict>
              <key>mount-point</key>
              <string>/Volumes/RetroArch Metal</string>
            </dict>
          </array>
        </dict>
        </plist>
        """
        XCTAssertEqual(
            EmulatorInstaller.parseDMGMountPoint(from: Data(plist.utf8)),
            "/Volumes/RetroArch Metal"
        )

        let withLeadingSLA = "Software License Agreement\nAgree Y/N? Y\n" + plist
        XCTAssertEqual(
            EmulatorInstaller.parseDMGMountPoint(from: Data(withLeadingSLA.utf8)),
            "/Volumes/RetroArch Metal"
        )
    }

    func testCatalogContainsSixteenUniqueEntriesWithBundleNames() {
        let all = EmulatorCatalog.all
        XCTAssertEqual(all.count, 16)
        let ids = Set(all.map(\.id))
        XCTAssertEqual(ids.count, 16)
        for descriptor in all {
            XCTAssertFalse(descriptor.appBundleNames.isEmpty, "\(descriptor.id) must define at least one app bundle")
        }
    }

    func testFallsBackToReleasesListWhenLatestReturns404() async throws {
        let transport = StubHTTPTransport { req in
            let urlString = req.url!.absoluteString
            if urlString.hasSuffix("/releases/latest") {
                return (
                    Data("{}".utf8),
                    HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                )
            }
            XCTAssertTrue(urlString.contains("/releases?per_page=5"))
            let json = """
            [
              {
                "tag_name": "draft-build",
                "html_url": "https://example.com/draft",
                "draft": true,
                "assets": []
              },
              {
                "tag_name": "2120-rc1",
                "html_url": "https://github.com/azahar-emu/azahar/releases/tag/2120-rc1",
                "draft": false,
                "prerelease": true,
                "assets": [
                  {
                    "name": "azahar-macos-universal-2120-rc1.zip",
                    "browser_download_url": "https://example.com/azahar-macos-universal.zip"
                  }
                ]
              }
            ]
            """
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-fallback-\(UUID().uuidString)", isDirectory: true)
        let checker = EmulatorUpdateChecker(transport: transport, searchDirectories: [emptyDir])
        let azahar = try XCTUnwrap(EmulatorCatalog.descriptor(id: "azahar"))
        let status = await checker.checkStatus(for: azahar)

        XCTAssertEqual(status.latestVersion, "2120-rc1")
        XCTAssertEqual(status.directDownloadURL?.absoluteString, "https://example.com/azahar-macos-universal.zip")
    }

    func testPickBestMacOSAssetRespectsHostArchitecture() {
        let arm64Asset = EmulatorUpdateChecker.GitHubAsset(
            name: "melonDS_1.0_mac_arm64.dmg",
            downloadURL: URL(string: "https://example.com/melonds-arm64.dmg")!
        )
        let intelAsset = EmulatorUpdateChecker.GitHubAsset(
            name: "melonDS_1.0_mac_x64.dmg",
            downloadURL: URL(string: "https://example.com/melonds-x64.dmg")!
        )
        let cemuIntelOnly = EmulatorUpdateChecker.GitHubAsset(
            name: "cemu-2.5-macos-12-x64.dmg",
            downloadURL: URL(string: "https://example.com/cemu-x64.dmg")!
        )

        XCTAssertEqual(
            EmulatorUpdateChecker.pickBestMacOSAsset(
                from: [intelAsset, arm64Asset],
                keywords: ["mac"],
                preferArm64: true
            )?.absoluteString,
            "https://example.com/melonds-arm64.dmg"
        )
        XCTAssertEqual(
            EmulatorUpdateChecker.pickBestMacOSAsset(
                from: [intelAsset, arm64Asset],
                keywords: ["mac"],
                preferArm64: false
            )?.absoluteString,
            "https://example.com/melonds-x64.dmg"
        )
        XCTAssertNil(
            EmulatorUpdateChecker.pickBestMacOSAsset(
                from: [arm64Asset],
                keywords: ["mac"],
                preferArm64: false
            )
        )
        // Rosetta 2 fallback for Intel-only macOS DMGs on Apple Silicon
        XCTAssertEqual(
            EmulatorUpdateChecker.pickBestMacOSAsset(
                from: [cemuIntelOnly],
                keywords: ["macos"],
                preferArm64: true
            )?.absoluteString,
            "https://example.com/cemu-x64.dmg"
        )
    }

    func testHomebrewCaskParserSelectsArm64VariationAndResolvesESDE() async throws {
        let json = """
        {
          "token": "es-de",
          "version": "3.2.0,1234",
          "url": "https://example.com/ES-DE-x64.dmg",
          "variations": {
            "arm64_sequoia": {
              "url": "https://example.com/ES-DE-arm64.dmg"
            }
          }
        }
        """

        let arm64Parsed = try XCTUnwrap(
            EmulatorUpdateChecker.parseHomebrewCask(data: Data(json.utf8), preferArm64: true)
        )
        XCTAssertEqual(arm64Parsed.version, "3.2.0")
        XCTAssertEqual(arm64Parsed.downloadURL.absoluteString, "https://example.com/ES-DE-arm64.dmg")

        let intelParsed = try XCTUnwrap(
            EmulatorUpdateChecker.parseHomebrewCask(data: Data(json.utf8), preferArm64: false)
        )
        XCTAssertEqual(intelParsed.version, "3.2.0")
        XCTAssertEqual(intelParsed.downloadURL.absoluteString, "https://example.com/ES-DE-x64.dmg")

        let transport = StubHTTPTransport { req in
            XCTAssertTrue(req.url!.absoluteString.hasSuffix("/api/cask/es-de.json"))
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }
        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-cask-\(UUID().uuidString)", isDirectory: true)
        let checker = EmulatorUpdateChecker(transport: transport, searchDirectories: [emptyDir])
        let esde = try XCTUnwrap(EmulatorCatalog.descriptor(id: "es-de"))
        XCTAssertTrue(esde.supportsAutomatedInstall)

        let status = await checker.checkStatus(for: esde)
        XCTAssertEqual(status.latestVersion, "3.2.0")
        XCTAssertNotNil(status.directDownloadURL)
        XCTAssertEqual(status.updateState, .notInstalled)
    }

    func testGitHub403FallsBackToHomebrewCaskForRetroArch() async throws {
        let transport = StubHTTPTransport { req in
            let urlString = req.url!.absoluteString
            if urlString.contains("api.github.com") {
                return (
                    Data("{\"message\":\"API rate limit exceeded\"}".utf8),
                    HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
                )
            }
            XCTAssertTrue(urlString.hasSuffix("/api/cask/retroarch-metal.json"))
            let caskJSON = """
            {
              "token": "retroarch-metal",
              "version": "1.20.0",
              "url": "https://buildbot.libretro.com/stable/1.20.0/apple/osx/universal/RetroArch_Metal.dmg"
            }
            """
            return (
                Data(caskJSON.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-403-fallback-\(UUID().uuidString)", isDirectory: true)
        let checker = EmulatorUpdateChecker(transport: transport, searchDirectories: [emptyDir])
        let retroArch = try XCTUnwrap(EmulatorCatalog.descriptor(id: "retroarch"))
        let status = await checker.checkStatus(for: retroArch)

        XCTAssertEqual(status.latestVersion, "1.20.0")
        XCTAssertEqual(
            status.directDownloadURL?.absoluteString,
            "https://buildbot.libretro.com/stable/1.20.0/apple/osx/universal/RetroArch_Metal.dmg"
        )
        XCTAssertNil(status.checkError)
    }

    func testInspectLocalDetectsVersionedAppBundleName() throws {
        let fm = FileManager.default
        let tempApps = fm.temporaryDirectory
            .appendingPathComponent("cartridgebay-versioned-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempApps) }

        let versionedApp = tempApps.appendingPathComponent("PCSX2-v2.2.0.app/Contents", isDirectory: true)
        try fm.createDirectory(at: versionedApp, withIntermediateDirectories: true)

        let checker = EmulatorUpdateChecker(searchDirectories: [tempApps], fileManager: fm)
        let pcsx2 = try XCTUnwrap(EmulatorCatalog.descriptor(id: "pcsx2"))
        let status = checker.inspectLocal(descriptor: pcsx2)

        XCTAssertEqual(
            status.installedAppURL?.lastPathComponent,
            "PCSX2-v2.2.0.app"
        )
    }

    func testGitHub403FallsBackToPublicWebExpandedAssetsForVita3K() async throws {
        let atomXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry>
            <title>continuous</title>
            <link rel="alternate" type="text/html" href="https://github.com/Vita3K/Vita3K/releases/tag/continuous"/>
          </entry>
        </feed>
        """
        let expandedHTML = """
        <ul>
          <li><a href="/Vita3K/Vita3K/releases/download/continuous/macos-latest.dmg">macos-latest.dmg</a></li>
          <li><a href="/Vita3K/Vita3K/releases/download/continuous/windows-latest.zip">windows-latest.zip</a></li>
        </ul>
        """

        let transport = StubHTTPTransport { req in
            let urlString = req.url!.absoluteString
            if urlString.contains("api.github.com") {
                return (
                    Data("{\"message\":\"API rate limit exceeded\"}".utf8),
                    HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
                )
            }
            if urlString.hasSuffix("/releases.atom") {
                return (
                    Data(atomXML.utf8),
                    HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                )
            }
            XCTAssertTrue(urlString.contains("/releases/expanded_assets/continuous"))
            return (
                Data(expandedHTML.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let emptyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cartridgebay-vita3k-web-\(UUID().uuidString)", isDirectory: true)
        let checker = EmulatorUpdateChecker(transport: transport, searchDirectories: [emptyDir])
        let vita3k = try XCTUnwrap(EmulatorCatalog.descriptor(id: "vita3k"))
        let status = await checker.checkStatus(for: vita3k)

        XCTAssertEqual(status.latestVersion, "continuous")
        XCTAssertEqual(
            status.directDownloadURL?.absoluteString,
            "https://github.com/Vita3K/Vita3K/releases/download/continuous/macos-latest.dmg"
        )
        XCTAssertNil(status.checkError)
    }
}
