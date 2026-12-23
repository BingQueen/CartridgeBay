import Foundation

public enum EmulatorUpdateState: Sendable, Equatable {
    case notInstalled
    case upToDate
    case updateAvailable
    case installedUnknownRemote
}

public struct EmulatorStatus: Sendable, Equatable, Identifiable {
    public var id: String { descriptor.id }
    public let descriptor: ManagedEmulatorDescriptor
    public var installedAppURL: URL?
    public var installedVersion: String?
    public var latestVersion: String?
    public var directDownloadURL: URL?
    public var releasePageURL: URL
    public var updateState: EmulatorUpdateState
    public var checkError: String?

    public init(
        descriptor: ManagedEmulatorDescriptor,
        installedAppURL: URL? = nil,
        installedVersion: String? = nil,
        releasePageURL: URL? = nil,
        updateState: EmulatorUpdateState = .notInstalled
    ) {
        self.descriptor = descriptor
        self.installedAppURL = installedAppURL
        self.installedVersion = installedVersion
        self.latestVersion = nil
        self.directDownloadURL = nil
        self.releasePageURL = releasePageURL ?? descriptor.homepageURL
        self.updateState = updateState
        self.checkError = nil
    }
}

public enum VersionComparator {
    /// Strips leading `v`/`V` prefix and trims whitespace.
    public static func normalize(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("v") || value.hasPrefix("V") {
            value = String(value.dropFirst())
        }
        return value
    }

    /// Compares leading numeric dot-separated components (e.g. `v2.2.0` > `2.1.99`, `2409` > `2407`).
    public static func isNewer(remote: String, thanLocal local: String) -> Bool {
        let remoteParts = numericComponents(from: normalize(remote))
        let localParts = numericComponents(from: normalize(local))

        guard !remoteParts.isEmpty, !localParts.isEmpty else {
            return false
        }

        let maxCount = max(remoteParts.count, localParts.count)
        for index in 0..<maxCount {
            let r = index < remoteParts.count ? remoteParts[index] : 0
            let l = index < localParts.count ? localParts[index] : 0
            if r != l {
                return r > l
            }
        }
        return false
    }

    private static func numericComponents(from value: String) -> [Int] {
        // Extract first run of digits and dots (ignoring trailing `-beta`, `+githash`, etc.)
        let allowed = CharacterSet(charactersIn: "0123456789.")
        var prefix = ""
        for scalar in value.unicodeScalars {
            if allowed.contains(scalar) {
                prefix.unicodeScalars.append(scalar)
            } else if !prefix.isEmpty {
                break
            }
        }
        return prefix.split(separator: ".").compactMap { Int($0) }
    }
}

/// Inspects locally installed macOS `.app` emulators and queries upstream release APIs for updates.
public struct EmulatorUpdateChecker: @unchecked Sendable {
    private let transport: HTTPTransport
    private let searchDirectories: [URL]
    private let fileManager: FileManager

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        searchDirectories: [URL]? = nil,
        fileManager: FileManager = .default
    ) {
        self.transport = transport
        if let searchDirectories {
            self.searchDirectories = searchDirectories
        } else {
            let localApps = fileManager.urls(for: .applicationDirectory, in: .localDomainMask)
            let userApps = fileManager.urls(for: .applicationDirectory, in: .userDomainMask)
            self.searchDirectories = localApps + userApps
        }
        self.fileManager = fileManager
    }

    /// Scans local Applications folders for `descriptor` without making any network requests.
    public func inspectLocal(descriptor: ManagedEmulatorDescriptor) -> EmulatorStatus {
        let appURL = findInstalledApp(for: descriptor)
        let localVersion = appURL.flatMap { Self.readBundleVersion(from: $0, fileManager: fileManager) }
        let defaultPageURL: URL
        switch descriptor.releaseSource {
        case .downloadPageOnly(let url):
            defaultPageURL = url
        case .githubTagWithDownloadPage(_, _, let url):
            defaultPageURL = url
        case .homebrewCask(_, let url):
            defaultPageURL = url
        default:
            defaultPageURL = descriptor.homepageURL
        }

        return EmulatorStatus(
            descriptor: descriptor,
            installedAppURL: appURL,
            installedVersion: localVersion,
            releasePageURL: defaultPageURL,
            updateState: appURL == nil ? .notInstalled : .installedUnknownRemote
        )
    }

    public func inspectAllLocal(descriptors: [ManagedEmulatorDescriptor] = EmulatorCatalog.all) -> [EmulatorStatus] {
        descriptors.map { inspectLocal(descriptor: $0) }
    }

    private static let homebrewCaskFallbackTokens: [String: String] = [
        "retroarch": "retroarch-metal",
        "pcsx2": "pcsx2",
        "duckstation": "duckstation",
        "snes9x": "snes9x",
        "rpcs3": "rpcs3",
        "cemu": "cemu",
        "azahar": "azahar",
        "melonds": "melonds",
        "mgba": "mgba",
        "flycast": "flycast",
        "xemu": "xemu",
        "ares": "ares"
    ]

    /// Inspects local install and fetches upstream version/download info for a single emulator.
    public func checkStatus(for descriptor: ManagedEmulatorDescriptor) async -> EmulatorStatus {
        var status = inspectLocal(descriptor: descriptor)

        do {
            switch descriptor.releaseSource {
            case .downloadPageOnly(let downloadURL):
                status.releasePageURL = downloadURL
                status.updateState = status.installedAppURL == nil ? .notInstalled : .installedUnknownRemote

            case .githubRelease(let owner, let repo, let assetKeywords):
                do {
                    let release = try await fetchLatestGitHubRelease(owner: owner, repo: repo)
                    status.latestVersion = release.tagName
                    status.releasePageURL = release.htmlURL
                    status.directDownloadURL = Self.pickBestMacOSAsset(
                        from: release.assets,
                        keywords: assetKeywords
                    )
                    status.updateState = Self.computeUpdateState(
                        installedAppURL: status.installedAppURL,
                        localVersion: status.installedVersion,
                        remoteVersion: release.tagName
                    )
                } catch {
                    if let fallbackToken = Self.homebrewCaskFallbackTokens[descriptor.id],
                       let cask = try? await fetchHomebrewCask(token: fallbackToken) {
                        status.latestVersion = cask.version
                        status.releasePageURL = descriptor.homepageURL
                        status.directDownloadURL = cask.downloadURL
                        status.updateState = Self.computeUpdateState(
                            installedAppURL: status.installedAppURL,
                            localVersion: status.installedVersion,
                            remoteVersion: cask.version
                        )
                    } else if let webRelease = try? await fetchGitHubReleaseViaWeb(owner: owner, repo: repo) {
                        status.latestVersion = webRelease.tagName
                        status.releasePageURL = webRelease.htmlURL
                        status.directDownloadURL = Self.pickBestMacOSAsset(
                            from: webRelease.assets,
                            keywords: assetKeywords
                        )
                        status.updateState = Self.computeUpdateState(
                            installedAppURL: status.installedAppURL,
                            localVersion: status.installedVersion,
                            remoteVersion: webRelease.tagName
                        )
                    } else {
                        throw error
                    }
                }

            case .retroArchMetal(let owner, let repo):
                do {
                    let release = try await fetchLatestGitHubRelease(owner: owner, repo: repo)
                    let cleanVersion = VersionComparator.normalize(release.tagName)
                    status.latestVersion = release.tagName
                    status.releasePageURL = release.htmlURL
                    if !cleanVersion.isEmpty {
                        status.directDownloadURL = URL(
                            string: "https://buildbot.libretro.com/stable/\(cleanVersion)/apple/osx/universal/RetroArch_Metal.dmg"
                        )
                    }
                    status.updateState = Self.computeUpdateState(
                        installedAppURL: status.installedAppURL,
                        localVersion: status.installedVersion,
                        remoteVersion: release.tagName
                    )
                } catch {
                    if let cask = try? await fetchHomebrewCask(token: "retroarch-metal") {
                        status.latestVersion = cask.version
                        status.releasePageURL = descriptor.homepageURL
                        status.directDownloadURL = cask.downloadURL
                        status.updateState = Self.computeUpdateState(
                            installedAppURL: status.installedAppURL,
                            localVersion: status.installedVersion,
                            remoteVersion: cask.version
                        )
                    } else {
                        throw error
                    }
                }

            case .githubTagWithDownloadPage(let owner, let repo, let downloadPageURL):
                let release = try await fetchLatestGitHubRelease(owner: owner, repo: repo)
                status.latestVersion = release.tagName
                status.releasePageURL = downloadPageURL
                status.directDownloadURL = nil
                status.updateState = Self.computeUpdateState(
                    installedAppURL: status.installedAppURL,
                    localVersion: status.installedVersion,
                    remoteVersion: release.tagName
                )

            case .homebrewCask(let token, let downloadPageURL):
                let cask = try await fetchHomebrewCask(token: token)
                status.latestVersion = cask.version
                status.releasePageURL = downloadPageURL
                status.directDownloadURL = cask.downloadURL
                status.updateState = Self.computeUpdateState(
                    installedAppURL: status.installedAppURL,
                    localVersion: status.installedVersion,
                    remoteVersion: cask.version
                )
            }
        } catch {
            status.checkError = error.localizedDescription
            status.updateState = status.installedAppURL == nil ? .notInstalled : .installedUnknownRemote
        }

        return status
    }

    public func checkAll(descriptors: [ManagedEmulatorDescriptor] = EmulatorCatalog.all) async -> [EmulatorStatus] {
        var resultsByID: [String: EmulatorStatus] = [:]
        await withTaskGroup(of: EmulatorStatus.self) { group in
            for descriptor in descriptors {
                group.addTask {
                    await self.checkStatus(for: descriptor)
                }
            }
            for await status in group {
                resultsByID[status.id] = status
            }
        }
        return descriptors.compactMap { resultsByID[$0.id] }
    }

    // MARK: - Local Bundle Inspection

    private func findInstalledApp(for descriptor: ManagedEmulatorDescriptor) -> URL? {
        let basePrefixes = descriptor.appBundleNames.map {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent.lowercased()
        }.filter { !$0.isEmpty }

        for directory in searchDirectories {
            // Exact bundle name match first
            for bundleName in descriptor.appBundleNames {
                let candidate = directory.appendingPathComponent(bundleName, isDirectory: true)
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
                    return candidate.standardizedFileURL
                }
            }

            // Fallback: versioned bundle names such as `PCSX2-v2.2.0.app`
            if let entries = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                let versionedMatch = entries
                    .filter { $0.pathExtension.lowercased() == "app" }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
                    .first { url in
                        var isDir: ObjCBool = false
                        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                            return false
                        }
                        let baseName = url.deletingPathExtension().lastPathComponent.lowercased()
                        return basePrefixes.contains { prefix in
                            baseName.hasPrefix(prefix + "-")
                                || baseName.hasPrefix(prefix + " ")
                                || baseName.hasPrefix(prefix + "_")
                        }
                    }
                if let versionedMatch {
                    return versionedMatch.standardizedFileURL
                }
            }
        }
        return nil
    }

    public static func readBundleVersion(from appURL: URL, fileManager: FileManager = .default) -> String? {
        let infoPlistURL = appURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        guard fileManager.fileExists(atPath: infoPlistURL.path),
              let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        if let shortVersion = (plist["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !shortVersion.isEmpty {
            return shortVersion
        }
        if let buildVersion = (plist["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !buildVersion.isEmpty {
            return buildVersion
        }
        return nil
    }

    // MARK: - GitHub Releases Parsing

    static var hostIsArm64: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    struct GitHubAsset {
        let name: String
        let downloadURL: URL

        init(name: String, downloadURL: URL) {
            self.name = name
            self.downloadURL = downloadURL
        }
    }

    private struct GitHubRelease {
        let tagName: String
        let htmlURL: URL
        let assets: [GitHubAsset]
    }

    private func makeGitHubRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func parseGitHubRelease(from json: [String: Any]) -> GitHubRelease? {
        guard let tagName = json["tag_name"] as? String,
              let htmlString = json["html_url"] as? String,
              let htmlURL = URL(string: htmlString) else {
            return nil
        }

        let rawAssets = json["assets"] as? [[String: Any]] ?? []
        let assets: [GitHubAsset] = rawAssets.compactMap { item in
            guard let name = item["name"] as? String,
                  let dlString = item["browser_download_url"] as? String,
                  let dlURL = URL(string: dlString) else {
                return nil
            }
            return GitHubAsset(name: name, downloadURL: dlURL)
        }

        return GitHubRelease(tagName: tagName, htmlURL: htmlURL, assets: assets)
    }

    private func fetchLatestGitHubRelease(owner: String, repo: String) async throws -> GitHubRelease {
        guard let latestURL = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") else {
            throw ScraperError.decodingError("Invalid GitHub API URL")
        }

        let (data, response) = try await transport.send(makeGitHubRequest(url: latestURL))
        if response.statusCode == 404 {
            return try await fetchFallbackGitHubRelease(owner: owner, repo: repo)
        }

        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, CartridgeBayL10n.tr("error.github.apiFailed", "GitHub API 请求失败"))
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let release = parseGitHubRelease(from: json) else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.github.badJSON", "GitHub Release JSON 格式异常"))
        }

        return release
    }

    private func fetchFallbackGitHubRelease(owner: String, repo: String) async throws -> GitHubRelease {
        guard let listURL = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=5") else {
            throw ScraperError.decodingError("Invalid GitHub API URL")
        }

        let (data, response) = try await transport.send(makeGitHubRequest(url: listURL))
        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, CartridgeBayL10n.tr("error.github.apiFailed", "GitHub API 请求失败"))
        }

        guard let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.github.badJSON", "GitHub Release JSON 格式异常"))
        }

        let nonDraftReleases = items.compactMap { item -> GitHubRelease? in
            if (item["draft"] as? Bool) == true {
                return nil
            }
            return parseGitHubRelease(from: item)
        }

        guard let chosen = nonDraftReleases.first(where: { !$0.assets.isEmpty }) ?? nonDraftReleases.first else {
            throw ScraperError.httpError(404, CartridgeBayL10n.tr("error.github.apiFailed", "GitHub API 请求失败"))
        }

        return chosen
    }

    // MARK: - GitHub Public Web Fallback (Rate-Limit Free)

    private func fetchGitHubReleaseViaWeb(owner: String, repo: String) async throws -> GitHubRelease {
        guard let atomURL = URL(string: "https://github.com/\(owner)/\(repo)/releases.atom") else {
            throw AppUpdateError.invalidResponse
        }
        var atomReq = URLRequest(url: atomURL)
        atomReq.timeoutInterval = 15
        atomReq.setValue("application/atom+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        atomReq.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")

        let (atomData, atomResp) = try await transport.send(atomReq)
        guard (200...299).contains(atomResp.statusCode),
              let latest = AppUpdateChecker.parseLatestReleaseFromAtom(data: atomData) else {
            throw AppUpdateError.httpError(atomResp.statusCode)
        }

        let encodedTag = latest.tagName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? latest.tagName
        guard let assetsURL = URL(string: "https://github.com/\(owner)/\(repo)/releases/expanded_assets/\(encodedTag)") else {
            throw AppUpdateError.invalidResponse
        }
        var assetsReq = URLRequest(url: assetsURL)
        assetsReq.timeoutInterval = 15
        assetsReq.setValue("text/html,*/*;q=0.8", forHTTPHeaderField: "Accept")
        assetsReq.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")

        let (htmlData, htmlResp) = try await transport.send(assetsReq)
        guard (200...299).contains(htmlResp.statusCode) else {
            throw AppUpdateError.httpError(htmlResp.statusCode)
        }

        let assets = Self.parseExpandedAssetsHTML(data: htmlData)
        return GitHubRelease(tagName: latest.tagName, htmlURL: latest.releaseURL, assets: assets)
    }

    static func parseExpandedAssetsHTML(data: Data) -> [GitHubAsset] {
        guard let html = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"href="(/[^"]+/releases/download/[^"]+)""#) else {
            return []
        }

        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var assets: [GitHubAsset] = []
        var seen: Set<String> = []
        for match in regex.matches(in: html, range: nsRange) {
            guard match.numberOfRanges > 1,
                  let pathRange = Range(match.range(at: 1), in: html) else {
                continue
            }
            let relativePath = String(html[pathRange])
            guard seen.insert(relativePath).inserted,
                  let fullURL = URL(string: "https://github.com" + relativePath) else {
                continue
            }
            let filename = fullURL.lastPathComponent.removingPercentEncoding ?? fullURL.lastPathComponent
            assets.append(GitHubAsset(name: filename, downloadURL: fullURL))
        }
        return assets
    }

    // MARK: - Homebrew Cask JSON API Parsing

    struct HomebrewCaskRelease: Equatable {
        let version: String
        let downloadURL: URL
    }

    private func fetchHomebrewCask(token: String) async throws -> HomebrewCaskRelease {
        guard let url = URL(string: "https://formulae.brew.sh/api/cask/\(token).json") else {
            throw ScraperError.decodingError("Invalid Homebrew Cask API URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)
        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, CartridgeBayL10n.tr("error.cask.apiFailed", "获取官方下载信息失败"))
        }

        guard let parsed = Self.parseHomebrewCask(data: data) else {
            throw ScraperError.decodingError(CartridgeBayL10n.tr("error.cask.badJSON", "官方下载信息格式异常"))
        }
        return parsed
    }

    static func parseHomebrewCask(
        data: Data,
        preferArm64: Bool = hostIsArm64
    ) -> HomebrewCaskRelease? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        var resolvedVersion = (json["version"] as? String) ?? ""
        var resolvedURLString = json["url"] as? String

        if let variations = json["variations"] as? [String: [String: Any]] {
            let preferredKeys: [String]
            if preferArm64 {
                preferredKeys = ["arm64_tahoe", "arm64_sequoia", "arm64_sonoma", "arm64_ventura"]
            } else {
                preferredKeys = ["tahoe", "sequoia", "sonoma", "ventura"]
            }

            let matchingVariation: [String: Any]? = preferredKeys.compactMap { variations[$0] }.first
                ?? variations.first(where: { key, _ in
                    preferArm64 ? key.hasPrefix("arm64_") : !key.hasPrefix("arm64_")
                })?.value

            if let matchingVariation {
                if let varURL = matchingVariation["url"] as? String, !varURL.isEmpty {
                    resolvedURLString = varURL
                }
                if let varVersion = matchingVariation["version"] as? String, !varVersion.isEmpty {
                    resolvedVersion = varVersion
                }
            }
        }

        guard let urlString = resolvedURLString,
              let downloadURL = URL(string: urlString),
              !resolvedVersion.isEmpty else {
            return nil
        }

        let cleanVersion = resolvedVersion.split(separator: ",").first.map(String.init) ?? resolvedVersion
        return HomebrewCaskRelease(version: cleanVersion, downloadURL: downloadURL)
    }

    static func pickBestMacOSAsset(
        from assets: [GitHubAsset],
        keywords: [String],
        preferArm64: Bool = hostIsArm64
    ) -> URL? {
        let supportedExts = [".dmg", ".zip", ".tar.xz", ".tar.gz", ".tgz"]
        let excludedTokens = [
            "windows", "win64", "win32", "mingw", "msvc",
            "linux", "appimage", "android", "dsym", "symbols",
            "freebsd", "flatpak", "ios", "tvos", "ubuntu", "debian", "source"
        ]
        let lowerKeywords = keywords.map { $0.lowercased() }

        var scored: [(score: Int, url: URL)] = []
        for asset in assets {
            let lower = asset.name.lowercased()
            if excludedTokens.contains(where: { lower.contains($0) }) {
                continue
            }

            let matchesExt = supportedExts.contains { lower.hasSuffix($0) }
            guard matchesExt else { continue }

            let matchesKeyword = lowerKeywords.isEmpty || lowerKeywords.contains { lower.contains($0) }
            guard matchesKeyword else { continue }

            let isUniversal = lower.contains("universal")
            let hasArm64 = lower.contains("arm64") || lower.contains("aarch64") || lower.contains("apple-silicon")
            let hasIntel = lower.contains("x86_64") || lower.contains("x64") || lower.contains("intel")
            let isArm64Only = hasArm64 && !isUniversal && !hasIntel
            let isIntelOnly = hasIntel && !isUniversal && !hasArm64

            if !preferArm64 && isArm64Only {
                continue
            }

            var score = 0
            if lower.hasSuffix(".dmg") { score += 50 }
            else if lower.hasSuffix(".zip") { score += 40 }
            else if lower.hasSuffix(".tar.xz") { score += 30 }
            else { score += 20 }

            if isUniversal { score += 30 }
            else if preferArm64 && isArm64Only { score += 25 }
            else if !preferArm64 && isIntelOnly { score += 25 }
            else if preferArm64 && isIntelOnly { score += 5 }

            if lower.contains("metal") { score += 10 }
            if lower.contains("macos") || lower.contains("osx") { score += 10 }

            scored.append((score, asset.downloadURL))
        }

        return scored.max(by: { $0.score < $1.score })?.url
    }

    private static func computeUpdateState(
        installedAppURL: URL?,
        localVersion: String?,
        remoteVersion: String
    ) -> EmulatorUpdateState {
        guard installedAppURL != nil else {
            return .notInstalled
        }
        guard let localVersion, !localVersion.isEmpty else {
            return .installedUnknownRemote
        }
        return VersionComparator.isNewer(remote: remoteVersion, thanLocal: localVersion)
            ? .updateAvailable
            : .upToDate
    }
}
