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

public enum AppUpdateError: Error, LocalizedError, Sendable {
    case httpError(Int)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .httpError(let code):
            return CartridgeBayL10n.fmt("error.update.httpStatus", "服务器返回 HTTP %d，请稍后重试", code)
        case .invalidResponse:
            return CartridgeBayL10n.tr("error.update.badJSON", "更新信息格式异常")
        }
    }
}

/// Checks CartridgeBay's own GitHub Releases endpoint for newer app versions,
/// falling back to the public Atom feed when GitHub API rate-limits (HTTP 403/429).
public struct AppUpdateChecker: Sendable {
    private let transport: HTTPTransport
    public let owner: String
    public let repo: String

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        owner: String = "BingQueen",
        repo: String = "CartridgeBay"
    ) {
        self.transport = transport
        self.owner = owner
        self.repo = repo
    }

    public func checkForUpdate(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let url = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            throw AppUpdateError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CartridgeBay/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)

        // No published release yet — treat gracefully as up to date.
        if response.statusCode == 404 {
            return .upToDate(currentVersion: currentVersion)
        }

        // GitHub API unauthenticated rate limit — fall back to public releases.atom (no API rate limit).
        if response.statusCode == 403 || response.statusCode == 429 {
            return try await checkForUpdateViaAtomFeed(currentVersion: currentVersion)
        }

        guard (200...299).contains(response.statusCode) else {
            throw AppUpdateError.httpError(response.statusCode)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              let htmlString = json["html_url"] as? String,
              let releaseURL = URL(string: htmlString) else {
            throw AppUpdateError.invalidResponse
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

    private func checkForUpdateViaAtomFeed(currentVersion: String) async throws -> AppUpdateCheckResult {
        guard let atomURL = URL(string: "https://github.com/\(owner)/\(repo)/releases.atom") else {
            throw AppUpdateError.invalidResponse
        }
        var request = URLRequest(url: atomURL)
        request.timeoutInterval = 15
        request.setValue("application/atom+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("CartridgeBay/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)
        if response.statusCode == 404 {
            return .upToDate(currentVersion: currentVersion)
        }
        guard (200...299).contains(response.statusCode) else {
            throw AppUpdateError.httpError(response.statusCode)
        }

        guard let release = Self.parseLatestReleaseFromAtom(data: data) else {
            return .upToDate(currentVersion: currentVersion)
        }

        if VersionComparator.isNewer(remote: release.tagName, thanLocal: currentVersion) {
            return .updateAvailable(currentVersion: currentVersion, release: release)
        }
        return .upToDate(currentVersion: currentVersion)
    }

    static func parseLatestReleaseFromAtom(data: Data) -> AppReleaseInfo? {
        guard let document = try? XMLDocument(data: data, options: [.nodePreserveWhitespace]),
              let root = document.rootElement() else {
            return nil
        }

        let entries = root.elements(forName: "entry")
        for entry in entries {
            let linkElements = entry.elements(forName: "link")
            guard let href = linkElements.first?.attribute(forName: "href")?.stringValue,
                  let releaseURL = URL(string: href) else {
                continue
            }
            let tagFromURL = releaseURL.lastPathComponent
            let titleTag = entry.elements(forName: "title").first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            let tagName = !tagFromURL.isEmpty ? tagFromURL : (titleTag ?? "")
            guard !tagName.isEmpty else { continue }
            return AppReleaseInfo(tagName: tagName, releaseURL: releaseURL, dmgDownloadURL: nil, releaseNotes: nil)
        }
        return nil
    }
}
