import Foundation
import XCTest
@testable import RetroMacCore

private final class MockUpdateTransport: HTTPTransport, @unchecked Sendable {
    private let handler: (URLRequest) throws -> (Data, HTTPURLResponse)

    init(handler: @escaping (URLRequest) throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try handler(request)
    }
}

final class AppUpdateCheckerTests: XCTestCase {
    func testDetectsNewerReleaseAndExtractsDMGURL() async throws {
        let transport = MockUpdateTransport { req in
            let json = """
            {
              "tag_name": "v0.2.0",
              "html_url": "https://github.com/BingQueen/RetroMac/releases/tag/v0.2.0",
              "body": "Bug fixes and improvements",
              "assets": [
                {
                  "name": "RetroMac-0.2.0-macOS.dmg",
                  "browser_download_url": "https://example.com/RetroMac-0.2.0-macOS.dmg"
                },
                {
                  "name": "RetroMac-0.2.0-macOS.dmg.sha256",
                  "browser_download_url": "https://example.com/RetroMac-0.2.0-macOS.dmg.sha256"
                }
              ]
            }
            """
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let checker = AppUpdateChecker(transport: transport)
        let result = try await checker.checkForUpdate(currentVersion: "0.1.0")
        guard case .updateAvailable(let current, let release) = result else {
            return XCTFail("Expected updateAvailable, got \(result)")
        }
        XCTAssertEqual(current, "0.1.0")
        XCTAssertEqual(release.tagName, "v0.2.0")
        XCTAssertEqual(release.dmgDownloadURL?.absoluteString, "https://example.com/RetroMac-0.2.0-macOS.dmg")
    }

    func testReturnsUpToDateWhenVersionMatches() async throws {
        let transport = MockUpdateTransport { req in
            let json = """
            {
              "tag_name": "v0.1.0",
              "html_url": "https://github.com/BingQueen/RetroMac/releases/tag/v0.1.0",
              "assets": []
            }
            """
            return (
                Data(json.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let checker = AppUpdateChecker(transport: transport)
        let result = try await checker.checkForUpdate(currentVersion: "0.1.0")
        XCTAssertEqual(result, .upToDate(currentVersion: "0.1.0"))
    }

    func testReturnsUpToDateGracefullyOn404() async throws {
        let transport = MockUpdateTransport { req in
            (
                Data("{}".utf8),
                HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            )
        }

        let checker = AppUpdateChecker(transport: transport)
        let result = try await checker.checkForUpdate(currentVersion: "0.1.0")
        XCTAssertEqual(result, .upToDate(currentVersion: "0.1.0"))
    }

    func testFallsBackToAtomFeedWhenGitHubAPIReturns403() async throws {
        let atomXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom">
          <title>Release notes from RetroMac</title>
          <entry>
            <title>v0.7.0</title>
            <link rel="alternate" type="text/html" href="https://github.com/BingQueen/RetroMac/releases/tag/v0.7.0"/>
          </entry>
        </feed>
        """

        let transport = MockUpdateTransport { req in
            if req.url!.absoluteString.contains("api.github.com") {
                return (
                    Data("{\"message\":\"API rate limit exceeded\"}".utf8),
                    HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
                )
            }
            XCTAssertTrue(req.url!.absoluteString.hasSuffix("/releases.atom"))
            return (
                Data(atomXML.utf8),
                HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            )
        }

        let checker = AppUpdateChecker(transport: transport)
        let result = try await checker.checkForUpdate(currentVersion: "0.6.0")
        guard case .updateAvailable(let current, let release) = result else {
            return XCTFail("Expected updateAvailable, got \(result)")
        }
        XCTAssertEqual(current, "0.6.0")
        XCTAssertEqual(release.tagName, "v0.7.0")
        XCTAssertEqual(release.releaseURL.absoluteString, "https://github.com/BingQueen/RetroMac/releases/tag/v0.7.0")
    }
}
