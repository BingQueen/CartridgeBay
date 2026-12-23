import Foundation

/// Zero-configuration artwork scraper backed by the official open-source Libretro Thumbnails server
/// (`https://thumbnails.libretro.com/`). Requires no account or API key.
public final class LibretroThumbnailScraperProvider: MetadataScraperProvider, @unchecked Sendable {
    public static let baseURL = URL(string: "https://thumbnails.libretro.com")!
    public static let githubRawBaseURL = URL(string: "https://raw.githubusercontent.com/libretro-thumbnails")!

    private let transport: HTTPTransport
    private let datMatcher: LibretroDATMatcher
    private let cacheLock = NSLock()
    private var directoryIndexCache: [String: [String]] = [:]

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        datMatcher: LibretroDATMatcher? = nil
    ) {
        self.transport = transport
        self.datMatcher = datMatcher ?? LibretroDATMatcher(transport: transport)
    }

    public static let systemDirectoryMap: [String: String] = [
        "nes": "Nintendo - Nintendo Entertainment System",
        "famicom": "Nintendo - Nintendo Entertainment System",
        "fds": "Nintendo - Family Computer Disk System",
        "snes": "Nintendo - Super Nintendo Entertainment System",
        "sfc": "Nintendo - Super Nintendo Entertainment System",
        "gb": "Nintendo - Game Boy",
        "gbc": "Nintendo - Game Boy Color",
        "gba": "Nintendo - Game Boy Advance",
        "nds": "Nintendo - Nintendo DS",
        "n3ds": "Nintendo - Nintendo 3DS",
        "3ds": "Nintendo - Nintendo 3DS",
        "n64": "Nintendo - Nintendo 64",
        "gc": "Nintendo - GameCube",
        "gamecube": "Nintendo - GameCube",
        "wii": "Nintendo - Wii",
        "wiiu": "Nintendo - Wii U",
        "virtualboy": "Nintendo - Virtual Boy",
        "psx": "Sony - PlayStation",
        "ps1": "Sony - PlayStation",
        "ps2": "Sony - PlayStation 2",
        "ps3": "Sony - PlayStation 3",
        "psp": "Sony - PlayStation Portable",
        "psvita": "Sony - PlayStation Vita",
        "vita": "Sony - PlayStation Vita",
        "megadrive": "Sega - Mega Drive - Genesis",
        "genesis": "Sega - Mega Drive - Genesis",
        "segacd": "Sega - Mega-CD - Sega CD",
        "megacd": "Sega - Mega-CD - Sega CD",
        "sega32x": "Sega - 32X",
        "mastersystem": "Sega - Master System - Mark III",
        "gamegear": "Sega - Game Gear",
        "saturn": "Sega - Saturn",
        "dreamcast": "Sega - Dreamcast",
        "naomi": "Sega - NAOMI",
        "pcengine": "NEC - PC Engine - TurboGrafx 16",
        "tg16": "NEC - PC Engine - TurboGrafx 16",
        "pcenginecd": "NEC - PC Engine CD - TurboGrafx-CD",
        "tg-cd": "NEC - PC Engine CD - TurboGrafx-CD",
        "arcade": "FBNeo - Arcade Games",
        "fbneo": "FBNeo - Arcade Games",
        "cps": "FBNeo - Arcade Games",
        "cps1": "FBNeo - Arcade Games",
        "cps2": "FBNeo - Arcade Games",
        "cps3": "FBNeo - Arcade Games",
        "mame": "MAME",
        "neogeo": "SNK - Neo Geo",
        "neogeocd": "SNK - Neo Geo CD",
        "ngp": "SNK - Neo Geo Pocket",
        "ngpc": "SNK - Neo Geo Pocket Color",
        "wonderswan": "Bandai - WonderSwan",
        "wonderswancolor": "Bandai - WonderSwan Color",
        "atari2600": "Atari - 2600",
        "atari7800": "Atari - 7800",
        "atarilynx": "Atari - Lynx",
        "msx": "Microsoft - MSX",
        "msx2": "Microsoft - MSX2",
        "xbox": "Microsoft - Xbox"
    ]

    public func scrape(game: GameEntry, config: ScraperConfiguration) async throws -> ScrapedGameResult {
        let systemKey = game.systemName.lowercased()
        guard let libretroSystem = Self.systemDirectoryMap[systemKey] else {
            throw ScraperError.unsupportedSystem(game.systemName)
        }

        let rawStem = game.romURL.deletingPathExtension().lastPathComponent
        let customScrapeTitle = game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let exactBase = customScrapeTitle.isEmpty ? rawStem : customScrapeTitle
        let sanitizedStem = Self.sanitizeFilename(exactBase)
        let exactFileName = "\(sanitizedStem).png"

        var matchedFileName: String?
        var useGitHubMirror = true

        // 1. Fast path: direct HEAD probe (GitHub raw mirror first, then thumbnails.libretro.com)
        if let ghURL = Self.githubThumbnailURL(system: libretroSystem, category: "Named_Boxarts", filename: exactFileName),
           await urlExists(ghURL) {
            matchedFileName = exactFileName
            useGitHubMirror = true
        } else if let exactURL = Self.thumbnailURL(system: libretroSystem, category: "Named_Boxarts", filename: exactFileName),
                  await urlExists(exactURL) {
            matchedFileName = exactFileName
            useGitHubMirror = false
        }

        // 2. Fuzzy path: try thumbnails.libretro.com directory listing first, then libretro-database DAT catalog + GitHub raw probe
        if matchedFileName == nil {
            let cleanedStem = ROMTitleCleaner.cleanTitle(from: rawStem)
            let cleanedDisplayName = ROMTitleCleaner.cleanTitle(from: game.name)
            var targets: [String] = []
            if !customScrapeTitle.isEmpty {
                targets.append(ROMTitleCleaner.cleanTitle(from: customScrapeTitle))
                targets.append(customScrapeTitle)
            }
            targets.append(cleanedStem)
            targets.append(cleanedDisplayName)
            targets.append(rawStem)

            if let entries = try? await fetchBoxartIndex(for: libretroSystem), !entries.isEmpty {
                if let candidate = Self.bestMatchingFilename(in: entries, targetTitles: targets) {
                    matchedFileName = candidate
                    useGitHubMirror = false
                }
            }

            if matchedFileName == nil {
                let datNames = await datMatcher.loadCanonicalGameNames(for: libretroSystem)
                let datEntries = datNames.map { "\(Self.sanitizeFilename($0)).png" }
                let ranked = Self.rankedMatchingFilenames(in: datEntries, targetTitles: targets, limit: 20)
                for candidate in ranked {
                    if let ghURL = Self.githubThumbnailURL(system: libretroSystem, category: "Named_Boxarts", filename: candidate),
                       await urlExists(ghURL) {
                        matchedFileName = candidate
                        useGitHubMirror = true
                        break
                    }
                }
            }
        }

        guard let matchedFileName else {
            throw ScraperError.notFound(game.name)
        }

        let coverURL = useGitHubMirror
            ? Self.githubThumbnailURL(system: libretroSystem, category: "Named_Boxarts", filename: matchedFileName)
            : Self.thumbnailURL(system: libretroSystem, category: "Named_Boxarts", filename: matchedFileName)
        let snapURL = useGitHubMirror
            ? Self.githubThumbnailURL(system: libretroSystem, category: "Named_Snaps", filename: matchedFileName)
            : Self.thumbnailURL(system: libretroSystem, category: "Named_Snaps", filename: matchedFileName)
        let titleURL = useGitHubMirror
            ? Self.githubThumbnailURL(system: libretroSystem, category: "Named_Titles", filename: matchedFileName)
            : Self.thumbnailURL(system: libretroSystem, category: "Named_Titles", filename: matchedFileName)

        return ScrapedGameResult(
            name: nil,
            artwork: ScrapedArtworkURLs(
                coverURL: coverURL,
                screenshotURL: snapURL,
                marqueeURL: titleURL
            )
        )
    }

    // MARK: - Helpers

    /// Libretro replaces `&*/:`<>?\|` with `_` in thumbnail filenames.
    public static func sanitizeFilename(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "&*/:`<>?\\|")
        return String(name.unicodeScalars.map { forbidden.contains($0) ? "_" : Character($0) })
    }

    public static func thumbnailURL(system: String, category: String, filename: String) -> URL? {
        baseURL
            .appendingPathComponent(system, isDirectory: true)
            .appendingPathComponent(category, isDirectory: true)
            .appendingPathComponent(filename, isDirectory: false)
    }

    public static func githubThumbnailURL(system: String, category: String, filename: String) -> URL? {
        let repoName = system.replacingOccurrences(of: " ", with: "_")
        return githubRawBaseURL
            .appendingPathComponent(repoName, isDirectory: true)
            .appendingPathComponent("master", isDirectory: true)
            .appendingPathComponent(category, isDirectory: true)
            .appendingPathComponent(filename, isDirectory: false)
    }

    private func urlExists(_ url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await transport.send(request) else {
            return false
        }
        return (200...299).contains(response.statusCode)
    }

    private func fetchBoxartIndex(for libretroSystem: String) async throws -> [String] {
        cacheLock.lock()
        let cached = directoryIndexCache[libretroSystem]
        cacheLock.unlock()
        if let cached {
            return cached
        }

        let indexURL = Self.baseURL
            .appendingPathComponent(libretroSystem, isDirectory: true)
            .appendingPathComponent("Named_Boxarts", isDirectory: true)

        var request = URLRequest(url: indexURL)
        request.timeoutInterval = 20
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport.send(request)
        guard (200...299).contains(response.statusCode) else {
            throw ScraperError.httpError(response.statusCode, "Libretro Thumbnails")
        }

        let parsed = Self.parseDirectoryListingPNGs(from: data)
        cacheLock.lock()
        directoryIndexCache[libretroSystem] = parsed
        cacheLock.unlock()
        return parsed
    }

    static func parseDirectoryListingPNGs(from data: Data) -> [String] {
        guard let html = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"href="([^"]+\.png)""#, options: [.caseInsensitive]) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        var results: [String] = []
        results.reserveCapacity(1024)
        for match in regex.matches(in: html, range: range) {
            guard match.numberOfRanges > 1,
                  let r = Range(match.range(at: 1), in: html) else {
                continue
            }
            let encoded = String(html[r])
            let decoded = encoded.removingPercentEncoding ?? encoded
            let file = (decoded as NSString).lastPathComponent
            if !file.isEmpty {
                results.append(file)
            }
        }
        return results
    }

    static func bestMatchingFilename(in entries: [String], targetTitles: [String]) -> String? {
        rankedMatchingFilenames(in: entries, targetTitles: targetTitles, limit: 1).first
    }

    static func rankedMatchingFilenames(
        in entries: [String],
        targetTitles: [String],
        limit: Int
    ) -> [String] {
        let normalizedTargets = targetTitles
            .map { normalizeForMatch($0) }
            .filter { !$0.isEmpty }
        guard !normalizedTargets.isEmpty else { return [] }

        var scored: [(file: String, score: Int)] = []

        for file in entries {
            let stem = (file as NSString).deletingPathExtension
            let cleanEntry = normalizeForMatch(ROMTitleCleaner.cleanTitle(from: stem))
            guard !cleanEntry.isEmpty else { continue }
            let compactEntry = cleanEntry.replacingOccurrences(of: " ", with: "")

            var score = 0
            for target in normalizedTargets {
                let compactTarget = target.replacingOccurrences(of: " ", with: "")
                if cleanEntry == target || (!compactTarget.isEmpty && compactEntry == compactTarget) {
                    score = max(score, 100)
                } else if cleanEntry.hasPrefix(target) || target.hasPrefix(cleanEntry) {
                    let ratio = min(cleanEntry.count, target.count) * 80 / max(cleanEntry.count, target.count)
                    score = max(score, ratio)
                } else if compactEntry.hasPrefix(compactTarget) || compactTarget.hasPrefix(compactEntry) {
                    let ratio = min(compactEntry.count, compactTarget.count) * 80 / max(compactEntry.count, compactTarget.count)
                    score = max(score, ratio)
                } else if cleanEntry.contains(target) || target.contains(cleanEntry) {
                    let ratio = min(cleanEntry.count, target.count) * 60 / max(cleanEntry.count, target.count)
                    score = max(score, ratio)
                }
            }

            if score >= 55 {
                let lowerFile = file.lowercased()
                if lowerFile.contains("(world") || lowerFile.contains("(usa") { score += 6 }
                else if lowerFile.contains("(japan") { score += 4 }
                else if lowerFile.contains("(europe") { score += 3 }

                // Demote hacks, betas, prototypes, pirates, demos, and bootlegs so official retail boxarts win.
                let demotedMarkers = ["hack)", "(beta", "(proto", "(demo", "(pirate", "(unl)", "(sample", "bootleg", "(virtual console"]
                if demotedMarkers.contains(where: { lowerFile.contains($0) }) {
                    score -= 25
                }

                scored.append((file, score))
            }
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.file.count < rhs.file.count
            }
            .prefix(limit)
            .map(\.file)
    }

    private static func normalizeForMatch(_ raw: String) -> String {
        let lowered = raw.lowercased()
        let allowed = CharacterSet.alphanumerics
        let letters = CharacterSet.letters
        let digits = CharacterSet.decimalDigits

        var chars: [Character] = []
        var prevWasLetter = false
        var prevWasDigit = false

        for scalar in lowered.unicodeScalars {
            if allowed.contains(scalar) {
                let isLetter = letters.contains(scalar)
                let isDigit = digits.contains(scalar)
                // Split letter<->digit boundaries so "Tekken6" matches "Tekken 6".
                if (prevWasLetter && isDigit) || (prevWasDigit && isLetter) {
                    chars.append(" ")
                }
                chars.append(Character(scalar))
                prevWasLetter = isLetter
                prevWasDigit = isDigit
            } else {
                chars.append(" ")
                prevWasLetter = false
                prevWasDigit = false
            }
        }

        return String(chars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
