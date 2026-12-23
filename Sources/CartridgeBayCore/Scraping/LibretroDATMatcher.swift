import Foundation

/// Resolves canonical No-Intro / Redump game titles from ROM CRC32 checksums using
/// official `libretro-database` `.dat` catalogs cached locally on demand.
///
/// This allows ROMs with localized or custom filenames (e.g. `超级玛丽.nes`) to resolve
/// to their exact canonical title (e.g. `Super Mario Bros. (World)`) without altering the
/// user's local display name.
public final class LibretroDATMatcher: @unchecked Sendable {
    public static let datBaseURL = URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/metadat/no-intro")!
    /// Primary official catalogs (`no-intro` + `redump` are merged when both exist, e.g. PSP).
    public static let primaryDATBaseURLs: [URL] = [
        URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/metadat/no-intro")!,
        URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/metadat/redump")!
    ]
    /// Secondary catalogs for arcade / legacy systems (`fbneo-split`, `dat`).
    public static let fallbackDATBaseURLs: [URL] = [
        URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/metadat/fbneo-split")!,
        URL(string: "https://raw.githubusercontent.com/libretro/libretro-database/master/dat")!
    ]

    private let transport: HTTPTransport
    private let cacheDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var memoryCache: [String: [String: String]] = [:]
    private var gameNamesCache: [String: [String]] = [:]

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        cacheDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.transport = transport
        self.fileManager = fileManager
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory.standardizedFileURL
        } else {
            let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.cacheDirectory = caches
                .appendingPathComponent("CartridgeBay", isDirectory: true)
                .appendingPathComponent("dat", isDirectory: true)
                .standardizedFileURL
        }
    }

    /// Looks up the canonical No-Intro / Redump title for `game` by computing CRC32 checksums
    /// (including headerless iNES / SNES copier-header variants) against the system's `.dat` file.
    public func lookupCanonicalTitle(for game: GameEntry) async -> String? {
        let systemKey = game.systemName.lowercased()
        guard let libretroSystem = LibretroThumbnailScraperProvider.systemDirectoryMap[systemKey] else {
            return nil
        }

        let candidateCRCs = Self.candidateCRC32Hexes(for: game.romURL, fileManager: fileManager)
        guard !candidateCRCs.isEmpty else { return nil }

        guard let crcMap = await loadCRCMap(for: libretroSystem) else {
            return nil
        }

        for crc in candidateCRCs {
            if let canonical = crcMap[crc] {
                return canonical
            }
        }
        return nil
    }

    /// Computes full-file CRC32 plus headerless CRC32 for `.nes` (16-byte iNES) and `.sfc`/`.smc` (512-byte copier header).
    public static func candidateCRC32Hexes(
        for fileURL: URL,
        maxBytes: Int64 = ROMHashes.defaultMaxHashBytes,
        fileManager: FileManager = .default
    ) -> [String] {
        guard let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
              let sizeNum = attrs[.size] as? NSNumber else {
            return []
        }
        let fileSize = sizeNum.int64Value
        guard fileSize > 0, fileSize <= maxBytes,
              let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else {
            return []
        }

        var hashes: [String] = []
        let ext = fileURL.pathExtension.lowercased()

        // No-Intro NES `.dat` hashes PRG+CHR without the 16-byte "NES\x1A" iNES header.
        if ext == "nes", data.count > 16,
           data[0] == 0x4E, data[1] == 0x45, data[2] == 0x53, data[3] == 0x1A {
            hashes.append(ROMHashes.computeCRC32Hex(data.dropFirst(16)))
        }

        // SNES copier-headered dumps have a 512-byte header.
        if (ext == "sfc" || ext == "smc"), data.count > 512, data.count % 1024 == 512 {
            hashes.append(ROMHashes.computeCRC32Hex(data.dropFirst(512)))
        }

        let fullCRC = ROMHashes.computeCRC32Hex(data)
        if !hashes.contains(fullCRC) {
            hashes.append(fullCRC)
        }
        return hashes
    }

    /// Returns all canonical game titles listed in the system's cached `.dat` catalog.
    public func loadCanonicalGameNames(for libretroSystem: String) async -> [String] {
        lock.lock()
        let cached = gameNamesCache[libretroSystem]
        lock.unlock()
        if let cached {
            return cached
        }

        guard let datData = await fetchOrLoadDATData(for: libretroSystem) else {
            return []
        }
        let names = Self.parseGameNames(data: datData)
        lock.lock()
        gameNamesCache[libretroSystem] = names
        lock.unlock()
        return names
    }

    private func loadCRCMap(for libretroSystem: String) async -> [String: String]? {
        lock.lock()
        let cached = memoryCache[libretroSystem]
        lock.unlock()
        if let cached {
            return cached
        }

        guard let datData = await fetchOrLoadDATData(for: libretroSystem) else {
            return nil
        }
        let parsed = Self.parseClrMameProDAT(data: datData)
        lock.lock()
        memoryCache[libretroSystem] = parsed
        lock.unlock()
        return parsed
    }

    private func fetchOrLoadDATData(for libretroSystem: String) async -> Data? {
        let localDAT = cacheDirectory.appendingPathComponent("\(libretroSystem).v3.dat", isDirectory: false)
        if fileManager.fileExists(atPath: localDAT.path),
           let data = try? Data(contentsOf: localDAT),
           !data.isEmpty {
            return data
        }

        // Merge no-intro + redump when both exist (e.g., PSP has PSN in no-intro and UMD in redump).
        var merged = Data()
        for baseURL in Self.primaryDATBaseURLs {
            if let data = await downloadDAT(from: baseURL, system: libretroSystem) {
                if !merged.isEmpty { merged.append(0x0A) }
                merged.append(data)
            }
        }

        if merged.isEmpty {
            for baseURL in Self.fallbackDATBaseURLs {
                if let data = await downloadDAT(from: baseURL, system: libretroSystem) {
                    merged = data
                    break
                }
            }
        }

        // MAME shares titles with FBNeo when MAME.dat is absent.
        if merged.isEmpty && libretroSystem == "MAME" {
            for baseURL in Self.fallbackDATBaseURLs {
                if let data = await downloadDAT(from: baseURL, system: "FBNeo - Arcade Games") {
                    merged = data
                    break
                }
            }
        }

        guard !merged.isEmpty else { return nil }
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try? merged.write(to: localDAT, options: .atomic)
        return merged
    }

    private func downloadDAT(from baseURL: URL, system: String) async -> Data? {
        let remoteURL = baseURL.appendingPathComponent("\(system).dat", isDirectory: false)
        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 20
        request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await transport.send(request),
              (200...299).contains(response.statusCode),
              !data.isEmpty else {
            return nil
        }
        return data
    }

    /// Extracts all unique canonical `game ( name "..." )` titles from ClrMamePro `.dat` data.
    public static func parseGameNames(data: Data) -> [String] {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            return []
        }
        var names: [String] = []
        var seen = Set<String>()
        var inGameBlock = false

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "game (" {
                inGameBlock = true
                continue
            }
            if line == ")" {
                inGameBlock = false
                continue
            }
            if inGameBlock, line.hasPrefix("name ") {
                if let extracted = extractQuotedValue(after: "name ", in: line),
                   !extracted.isEmpty,
                   seen.insert(extracted).inserted {
                    names.append(extracted)
                }
                inGameBlock = false
            }
        }
        return names
    }

    /// Parses ClrMamePro `.dat` text into `[lowercasedCRC32: canonicalGameName]`.
    public static func parseClrMameProDAT(data: Data) -> [String: String] {
        guard let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            return [:]
        }

        var map: [String: String] = [:]
        var currentGameName: String?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "game (" {
                currentGameName = nil
                continue
            }
            if line == ")" {
                currentGameName = nil
                continue
            }

            if currentGameName == nil, line.hasPrefix("name ") {
                if let extracted = extractQuotedValue(after: "name ", in: line) {
                    currentGameName = extracted
                }
                continue
            }

            if let gameName = currentGameName, line.hasPrefix("rom (") {
                if let crc = extractHexToken(after: " crc ", in: line) {
                    if map[crc] == nil {
                        map[crc] = gameName
                    }
                }
            }
        }

        return map
    }

    private static func extractQuotedValue(after prefix: String, in line: String) -> String? {
        guard line.hasPrefix(prefix) else { return nil }
        let rest = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        if rest.hasPrefix("\"") {
            let inner = rest.dropFirst()
            if let endQuote = inner.firstIndex(of: "\"") {
                return String(inner[..<endQuote])
            }
        }
        return rest.isEmpty ? nil : String(rest)
    }

    private static func extractHexToken(after marker: String, in line: String) -> String? {
        guard let range = line.range(of: marker, options: .caseInsensitive) else {
            return nil
        }
        let remainder = line[range.upperBound...]
        let token = remainder.prefix { $0.isHexDigit }
        guard token.count == 8 else { return nil }
        return token.lowercased()
    }
}
