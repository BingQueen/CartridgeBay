import Foundation
import XCTest
@testable import RetroMacCore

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
            .appendingPathComponent("retromac-apps-\(UUID().uuidString)", isDirectory: true)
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
            .appendingPathComponent("retromac-empty-\(UUID().uuidString)", isDirectory: true)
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
    }
}
