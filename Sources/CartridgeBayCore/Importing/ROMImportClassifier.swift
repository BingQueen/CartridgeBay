import Foundation

/// Outcome of inspecting a dropped ROM file or multi-file bundle.
public enum ClassificationResult: Sendable, Equatable {
    case confident(systemName: String, reason: String)
    case ambiguous(candidates: [String], suggestedSystem: String?, reason: String)
    case installablePackage(kind: EmulatorPackageKind, reason: String)
    case unsupported(reason: String)

    public var defaultSelectedSystem: String? {
        switch self {
        case .confident(let systemName, _):
            return systemName
        case .ambiguous(_, let suggestedSystem, _):
            return suggestedSystem
        case .installablePackage, .unsupported:
            return nil
        }
    }

    public var reason: String {
        switch self {
        case .confident(_, let reason):
            return reason
        case .ambiguous(_, _, let reason):
            return reason
        case .installablePackage(_, let reason):
            return reason
        case .unsupported(let reason):
            return reason
        }
    }
}

/// A single importable game unit (primary ROM file plus any `.cue`/`.m3u` companion tracks).
public struct ImportItem: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let primaryURL: URL
    public let companionURLs: [URL]
    public let classification: ClassificationResult
    public var selectedSystemName: String?

    public init(
        id: UUID = UUID(),
        primaryURL: URL,
        companionURLs: [URL] = [],
        classification: ClassificationResult,
        selectedSystemName: String? = nil
    ) {
        self.id = id
        self.primaryURL = primaryURL.standardizedFileURL
        self.companionURLs = companionURLs.map(\.standardizedFileURL)
        self.classification = classification
        self.selectedSystemName = selectedSystemName ?? classification.defaultSelectedSystem
    }

    public var displayName: String {
        primaryURL.lastPathComponent
    }

    public var allURLs: [URL] {
        [primaryURL] + companionURLs
    }

    public var installablePackageKind: EmulatorPackageKind? {
        if case .installablePackage(let kind, _) = classification {
            return kind
        }
        return nil
    }

    public var isActionable: Bool {
        selectedSystemName != nil || installablePackageKind != nil
    }
}

/// 3-tier ROM classifier supporting companion file grouping (`.cue`/`.m3u`),
/// binary magic-byte / ZIP header inspection, and unique extension matching.
public enum ROMImportClassifier {
    private static let consoleExtensionHints: [String: String] = [
        ".nes": "nes",
        ".unf": "nes",
        ".unif": "nes",
        ".sfc": "snes",
        ".smc": "snes",
        ".bs": "snes",
        ".gba": "gba",
        ".agb": "gba",
        ".gb": "gb",
        ".gbc": "gbc",
        ".n64": "n64",
        ".z64": "n64",
        ".v64": "n64",
        ".nds": "nds",
        ".dsi": "nds",
        ".3ds": "3ds",
        ".3dsx": "3ds",
        ".cci": "3ds",
        ".cxi": "3ds",
        ".wua": "wiiu",
        ".wud": "wiiu",
        ".wux": "wiiu",
        ".rpx": "wiiu",
        ".xiso": "xbox",
        ".vpk": "psvita",
        ".md": "megadrive",
        ".gen": "megadrive",
        ".smd": "megadrive",
        ".gg": "gamegear",
        ".sms": "mastersystem",
        ".pce": "pcengine"
    ]

    /// Expands folders, groups `.cue`/`.m3u` companion files, and classifies every item against `systems`.
    public static func prepareItems(
        from droppedURLs: [URL],
        systems: [GameSystem],
        fileManager: FileManager = .default
    ) -> [ImportItem] {
        let files = expandDroppedURLs(droppedURLs, fileManager: fileManager)
        let availablePaths = Set(files.map { $0.standardizedFileURL.path })
        let filesByPath = Dictionary(
            uniqueKeysWithValues: files.map { ($0.standardizedFileURL.path, $0.standardizedFileURL) }
        )

        var companionMap: [String: [URL]] = [:]
        var consumedCompanionPaths: Set<String> = []

        // Group `.m3u` and `.cue` playlists first so referenced discs/bins travel with them.
        let orderedForGrouping = files.sorted { lhs, rhs in
            let lExt = lhs.pathExtension.lowercased()
            let rExt = rhs.pathExtension.lowercased()
            if lExt == "m3u" && rExt != "m3u" { return true }
            if rExt == "m3u" && lExt != "m3u" { return false }
            if lExt == "cue" && rExt != "cue" { return true }
            if rExt == "cue" && lExt != "cue" { return false }
            return lhs.path < rhs.path
        }

        for file in orderedForGrouping {
            let stdPath = file.standardizedFileURL.path
            let ext = file.pathExtension.lowercased()
            guard ext == "cue" || ext == "m3u" else { continue }
            guard !consumedCompanionPaths.contains(stdPath) else { continue }

            let refs = ext == "cue" ? parseCueReferences(fileURL: file) : parseM3UReferences(fileURL: file)
            var companions: [URL] = []
            for refURL in refs {
                let refPath = refURL.standardizedFileURL.path
                guard refPath != stdPath else { continue }
                if availablePaths.contains(refPath), let existing = filesByPath[refPath] {
                    if !consumedCompanionPaths.contains(refPath) {
                        companions.append(existing)
                        consumedCompanionPaths.insert(refPath)
                    }
                    // If an .m3u references a .cue, also pull in the .cue's own .bin tracks.
                    if ext == "m3u" && refURL.pathExtension.lowercased() == "cue" {
                        for subRef in parseCueReferences(fileURL: existing) {
                            let subPath = subRef.standardizedFileURL.path
                            if availablePaths.contains(subPath),
                               !consumedCompanionPaths.contains(subPath),
                               let subFile = filesByPath[subPath] {
                                companions.append(subFile)
                                consumedCompanionPaths.insert(subPath)
                            }
                        }
                    }
                } else if fileManager.fileExists(atPath: refPath) && !consumedCompanionPaths.contains(refPath) {
                    companions.append(refURL.standardizedFileURL)
                    consumedCompanionPaths.insert(refPath)
                    if ext == "m3u" && refURL.pathExtension.lowercased() == "cue" {
                        for subRef in parseCueReferences(fileURL: refURL) where fileManager.fileExists(atPath: subRef.path) {
                            let subPath = subRef.standardizedFileURL.path
                            if !consumedCompanionPaths.contains(subPath) {
                                companions.append(subRef.standardizedFileURL)
                                consumedCompanionPaths.insert(subPath)
                            }
                        }
                    }
                }
            }
            companionMap[stdPath] = companions
        }

        var items: [ImportItem] = []
        for file in files {
            let stdURL = file.standardizedFileURL
            if consumedCompanionPaths.contains(stdURL.path) {
                continue
            }
            let companions = companionMap[stdURL.path] ?? []
            let classification = classify(
                fileURL: stdURL,
                companionURLs: companions,
                systems: systems,
                fileManager: fileManager
            )
            items.append(
                ImportItem(
                    primaryURL: stdURL,
                    companionURLs: companions,
                    classification: classification
                )
            )
        }

        return items.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    public static func classify(
        fileURL: URL,
        companionURLs: [URL] = [],
        systems: [GameSystem],
        fileManager: FileManager = .default
    ) -> ClassificationResult {
        let ext = fileURL.pathExtension.lowercased()
        let dotExt = ext.isEmpty ? "" : ".\(ext)"
        let availableSystemNames = Set(systems.map(\.name))

        // Tier 0: Installable emulator package formats (3DS .cia, PS3 .pkg / .rap)
        if let pkgKind = PackageInstallService.packageKind(for: fileURL) {
            return .installablePackage(kind: pkgKind, reason: pkgKind.localizedReason)
        }

        // Tier 1: Magic bytes / archive header inspection
        if let headerResult = classifyByHeader(
            fileURL: fileURL,
            ext: ext,
            companionURLs: companionURLs,
            availableSystemNames: availableSystemNames,
            fileManager: fileManager
        ) {
            return headerResult
        }

        // Tier 2: Extension match across loaded systems
        guard !dotExt.isEmpty else {
            return .unsupported(reason: CartridgeBayL10n.tr("import.reason.noExt", "文件没有扩展名"))
        }

        let matched = systems.filter { $0.extensions.contains(dotExt) }
        if matched.count == 1 {
            return .confident(systemName: matched[0].name, reason: CartridgeBayL10n.fmt("import.reason.uniqueExt", "唯一后缀 %@", dotExt))
        }
        if matched.count > 1 {
            return .ambiguous(
                candidates: matched.map(\.name),
                suggestedSystem: matched.first?.name,
                reason: CartridgeBayL10n.fmt("import.reason.sharedExt", "多机种共用后缀 %@", dotExt)
            )
        }

        return .unsupported(reason: CartridgeBayL10n.fmt("import.reason.unknownExt", "未匹配已配置机种的后缀 %@", dotExt))
    }

    // MARK: - Playlist Parsing

    public static func parseCueReferences(fileURL: URL) -> [URL] {
        guard let content = (try? String(contentsOf: fileURL, encoding: .utf8))
            ?? (try? String(contentsOf: fileURL, encoding: .isoLatin1)) else {
            return []
        }
        let baseDir = fileURL.deletingLastPathComponent()
        var refs: [URL] = []

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.uppercased().hasPrefix("FILE ") else { continue }
            let afterFile = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            let fileName: String
            if afterFile.hasPrefix("\"") {
                let inner = afterFile.dropFirst()
                if let endQuote = inner.firstIndex(of: "\"") {
                    fileName = String(inner[..<endQuote])
                } else {
                    continue
                }
            } else {
                guard let token = afterFile.split(whereSeparator: { $0.isWhitespace }).first else {
                    continue
                }
                fileName = String(token)
            }
            if !fileName.isEmpty {
                refs.append(baseDir.appendingPathComponent(fileName).standardizedFileURL)
            }
        }
        return refs
    }

    public static func parseM3UReferences(fileURL: URL) -> [URL] {
        guard let content = (try? String(contentsOf: fileURL, encoding: .utf8))
            ?? (try? String(contentsOf: fileURL, encoding: .isoLatin1)) else {
            return []
        }
        let baseDir = fileURL.deletingLastPathComponent()
        var refs: [URL] = []

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            refs.append(baseDir.appendingPathComponent(line).standardizedFileURL)
        }
        return refs
    }

    // MARK: - Header & ZIP Inspection

    private static func classifyByHeader(
        fileURL: URL,
        ext: String,
        companionURLs: [URL],
        availableSystemNames: Set<String>,
        fileManager: FileManager
    ) -> ClassificationResult? {
        switch ext {
        case "zip":
            return classifyZIP(fileURL: fileURL, availableSystemNames: availableSystemNames)
        case "iso", "gcm":
            return classifyISOMagic(fileURL: fileURL, availableSystemNames: availableSystemNames, fileManager: fileManager)
        case "rvz":
            return classifyRVZMagic(fileURL: fileURL, availableSystemNames: availableSystemNames)
        case "bin":
            return classifyBinMagic(fileURL: fileURL, availableSystemNames: availableSystemNames)
        case "cue":
            if let firstBin = companionURLs.first(where: { $0.pathExtension.lowercased() == "bin" }),
               let detected = classifyBinMagic(fileURL: firstBin, availableSystemNames: availableSystemNames) {
                return detected
            }
            return nil
        default:
            return nil
        }
    }

    private static func classifyZIP(fileURL: URL, availableSystemNames: Set<String>) -> ClassificationResult? {
        let entryNames = readZIPFilenames(fileURL: fileURL, maxEntries: 64)
        guard !entryNames.isEmpty else { return nil }

        var detectedSystems: Set<String> = []
        var detectedExts: Set<String> = []
        for name in entryNames {
            let lower = name.lowercased()
            if lower.hasSuffix("/") { continue }
            let innerExt = URL(fileURLWithPath: lower).pathExtension
            guard !innerExt.isEmpty else { continue }
            let dotExt = ".\(innerExt)"
            if let systemName = consoleExtensionHints[dotExt], availableSystemNames.contains(systemName) {
                detectedSystems.insert(systemName)
                detectedExts.insert(dotExt)
            }
        }

        if detectedSystems.count == 1, let target = detectedSystems.first {
            let extLabel = detectedExts.sorted().joined(separator: ", ")
            return .confident(systemName: target, reason: CartridgeBayL10n.fmt("import.reason.zipInner", "ZIP 内含 %@", extLabel))
        }

        if entryNames.count >= 2 && detectedSystems.isEmpty && availableSystemNames.contains("arcade") {
            return .ambiguous(
                candidates: ["arcade"] + availableSystemNames.filter { $0 != "arcade" }.sorted(),
                suggestedSystem: "arcade",
                reason: CartridgeBayL10n.tr("import.reason.zipArcade", "ZIP 内含多个二进制文件，疑似街机 ROM")
            )
        }

        return nil
    }

    /// Reads entry filenames directly from ZIP Local File Headers (`PK\x03\x04`) with zero external dependencies.
    public static func readZIPFilenames(fileURL: URL, maxEntries: Int = 64) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return []
        }
        defer { try? handle.close() }

        var names: [String] = []
        for _ in 0..<maxEntries {
            guard let header = try? handle.read(upToCount: 30), header.count == 30 else {
                break
            }
            let bytes = [UInt8](header)
            // Signature PK\x03\x04
            guard bytes[0] == 0x50, bytes[1] == 0x4B, bytes[2] == 0x03, bytes[3] == 0x04 else {
                break
            }
            let compressedSize = UInt64(readUInt32LE(bytes, offset: 18))
            let nameLength = Int(readUInt16LE(bytes, offset: 26))
            let extraLength = Int(readUInt16LE(bytes, offset: 28))

            guard let nameData = try? handle.read(upToCount: nameLength), nameData.count == nameLength else {
                break
            }
            if let name = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) {
                names.append(name)
            }

            let skip = UInt64(extraLength) + compressedSize
            guard let currentOffset = try? handle.offset() else { break }
            do {
                try handle.seek(toOffset: currentOffset + skip)
            } catch {
                break
            }
        }
        return names
    }

    private static func classifyISOMagic(
        fileURL: URL,
        availableSystemNames: Set<String>,
        fileManager: FileManager
    ) -> ClassificationResult? {
        guard let data = readPrefix(fileURL: fileURL, length: 65536) else { return nil }
        let bytes = [UInt8](data)

        // Wii magic word at 0x18
        if bytes.count >= 0x1C,
           bytes[0x18] == 0x5D, bytes[0x19] == 0x1C, bytes[0x1A] == 0x9E, bytes[0x1B] == 0xA3,
           availableSystemNames.contains("wii") {
            return .confident(systemName: "wii", reason: CartridgeBayL10n.tr("import.reason.wiiISO", "Wii 光盘头匹配"))
        }

        // GameCube magic word at 0x1C
        if bytes.count >= 0x20,
           bytes[0x1C] == 0xC2, bytes[0x1D] == 0x33, bytes[0x1E] == 0x9F, bytes[0x1F] == 0x3D,
           availableSystemNames.contains("gc") {
            return .confident(systemName: "gc", reason: CartridgeBayL10n.tr("import.reason.gcISO", "GameCube 光盘头匹配"))
        }

        // ISO9660 primary volume descriptor slice around 0x8000
        if bytes.count >= 0x8040 {
            let pvdSlice = bytes[0x8000..<0x8040]
            let pvdText = String(bytes: pvdSlice, encoding: .ascii) ?? ""
            if pvdText.contains("PSP GAME"), availableSystemNames.contains("psp") {
                return .confident(systemName: "psp", reason: CartridgeBayL10n.tr("import.reason.pspISO", "PSP ISO 光盘头匹配"))
            }
            if pvdText.contains("PLAYSTATION") {
                let candidates = ["ps2", "psx"].filter { availableSystemNames.contains($0) }
                if !candidates.isEmpty {
                    let size = (try? fileManager.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                    let suggested: String?
                    if size > 750 * 1024 * 1024 && candidates.contains("ps2") {
                        suggested = "ps2"
                    } else if candidates.contains("psx") {
                        suggested = "psx"
                    } else {
                        suggested = candidates.first
                    }
                    if candidates.count == 1 {
                        return .confident(systemName: candidates[0], reason: CartridgeBayL10n.tr("import.reason.psISO", "PlayStation 光盘头匹配"))
                    }
                    return .ambiguous(
                        candidates: candidates,
                        suggestedSystem: suggested,
                        reason: CartridgeBayL10n.tr("import.reason.psISOAmbiguous", "PlayStation 光盘镜像（按体积推测）")
                    )
                }
            }
        }

        return nil
    }

    private static func classifyRVZMagic(
        fileURL: URL,
        availableSystemNames: Set<String>
    ) -> ClassificationResult? {
        guard let data = readPrefix(fileURL: fileURL, length: 0x100) else { return nil }
        let bytes = [UInt8](data)
        // RVZ magic "RVZ\x01"
        guard bytes.count >= 0x80,
              bytes[0] == 0x52, bytes[1] == 0x56, bytes[2] == 0x5A, bytes[3] == 0x01 else {
            return nil
        }

        // Embedded disc header starts at 0x58 in RVZ files (0x58 + 0x18 = 0x70 for Wii, 0x58 + 0x1C = 0x74 for GC).
        if bytes[0x70] == 0x5D, bytes[0x71] == 0x1C, bytes[0x72] == 0x9E, bytes[0x73] == 0xA3,
           availableSystemNames.contains("wii") {
            return .confident(systemName: "wii", reason: CartridgeBayL10n.tr("import.reason.rvzWii", "RVZ 内嵌 Wii 光盘头"))
        }
        if bytes[0x74] == 0xC2, bytes[0x75] == 0x33, bytes[0x76] == 0x9F, bytes[0x77] == 0x3D,
           availableSystemNames.contains("gc") {
            return .confident(systemName: "gc", reason: CartridgeBayL10n.tr("import.reason.rvzGC", "RVZ 内嵌 GameCube 光盘头"))
        }
        return nil
    }

    private static func classifyBinMagic(
        fileURL: URL,
        availableSystemNames: Set<String>
    ) -> ClassificationResult? {
        guard let data = readPrefix(fileURL: fileURL, length: 0x9400) else { return nil }
        let bytes = [UInt8](data)

        if bytes.count >= 0x120 {
            let mdText = String(bytes: bytes[0x100..<0x120], encoding: .ascii) ?? ""
            if (mdText.contains("SEGA MEGA DRIVE") || mdText.contains("SEGA GENESIS")),
               availableSystemNames.contains("megadrive") {
                return .confident(systemName: "megadrive", reason: CartridgeBayL10n.tr("import.reason.mdBin", "Mega Drive 卡带头匹配"))
            }
        }

        if bytes.count >= 0x9340 {
            let psxText = String(bytes: bytes[0x9320..<0x9340], encoding: .ascii) ?? ""
            if psxText.contains("PLAYSTATION"), availableSystemNames.contains("psx") {
                return .confident(systemName: "psx", reason: CartridgeBayL10n.tr("import.reason.psxBin", "PlayStation 光盘扇区头匹配"))
            }
        }

        return nil
    }

    // MARK: - Helpers

    private static func expandDroppedURLs(_ urls: [URL], fileManager: FileManager) -> [URL] {
        var collected: [URL] = []
        var seen: Set<String> = []

        func appendFile(_ url: URL) {
            let std = url.standardizedFileURL
            guard !std.lastPathComponent.hasPrefix(".") else { return }
            guard seen.insert(std.path).inserted else { return }
            collected.append(std)
        }

        for url in urls {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                appendFile(url)
                continue
            }
            let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey]
            guard let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let child as URL in enumerator {
                guard let values = try? child.resourceValues(forKeys: Set(keys)),
                      values.isHidden != true,
                      values.isRegularFile == true else { continue }
                appendFile(child)
            }
        }
        return collected
    }

    private static func readPrefix(fileURL: URL, length: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return nil
        }
        defer { try? handle.close() }
        return try? handle.read(upToCount: length)
    }

    private static func readUInt16LE(_ bytes: [UInt8], offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
