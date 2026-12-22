import Foundation

public struct AppReleaseInfo: Sendable, Equatable {
    public let tagName: String
    public let releaseURL: URL
    public let dmgDownloadURL: URL?
    public let releaseNotes: String?

    public init(
        tagName: String,
        releaseURL: URL,
        dmgDownloadURL: URL? = nil,
        releaseNotes: String? = nil
    ) {
        self.tagName = tagName
        self.releaseURL = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.releaseNotes = releaseNotes
    }
}

public enum AppUpdateCheckResult: Sendable, Equatable {
    case upToDate(currentVersion: String)
    case updateAvailable(currentVersion: String, release: AppReleaseInfo)
}

/// Checks RetroMac's own GitHub Releases endpoint for newer app versions.
public struct AppUpdateChecker: Sendable {
    private let transport: HTTPTransport
    public let owner: String
    public let repo: String

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        owner: String = "BingQueen",
        repo: String = "RetroMac"
    ) {
        self.transport = transport
        self.owner = owner
        self.repo = repo
    }

    public func checkForUpdate(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            throw ScraperError.decodingError("Invalid GitHub Releases URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RetroMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)

        // No published release yet — treat gracefully as up to date.
        if response.statusCode == 404 {
            return .upToDate(currentVersion: currentVersion)
        }
        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, RetroMacL10n.tr("error.update.checkFailed", "检查应用更新失败"))
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              let htmlString = json["html_url"] as? String,
              let releaseURL = URL(string: htmlString) else {
            throw ScraperError.decodingError(RetroMacL10n.tr("error.update.badJSON", "Release JSON 格式异常"))
        }

        let assets = json["assets"] as? [[String: Any]] ?? []
        let dmgURL = assets.compactMap { asset -> URL? in
            guard let name = asset["name"] as? String,
                  name.lowercased().hasSuffix(".dmg"),
                  let rawURL = asset["browser_download_url"] as? String else {
                return nil
            }
            return URL(string: rawURL)
        }.first

        let notes = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        if VersionComparator.isNewer(remote: tagName, thanLocal: currentVersion) {
            return .updateAvailable(
                currentVersion: currentVersion,
                release: AppReleaseInfo(
                    tagName: tagName,
                    releaseURL: releaseURL,
                    dmgDownloadURL: dmgURL,
                    releaseNotes: notes?.isEmpty == true ? nil : notes
                )
            )
        }

        return .upToDate(currentVersion: currentVersion)
    }
}
