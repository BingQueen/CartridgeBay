import Foundation

/// Metadata describing a known user-supplied BIOS/firmware folder for local presence checks.
/// CartridgeBay never bundles or downloads copyrighted BIOS files.
public struct BIOSRequirement: Sendable, Equatable, Identifiable {
    public let id: String
    public let emulatorName: String
    public let title: String
    public var localizedTitle: String {
        CartridgeBayL10n.tr("bios.item.\(id)", title)
    }
    public let relativeDirectoryFromHome: String
    public let acceptedFilenames: [String]
    public let anyFileExtensions: [String]
    public let isRequired: Bool
    public let officialDownloadPageURL: URL?

    public struct Options: Sendable, Equatable {
        public var anyFileExtensions: [String]
        public var officialDownloadPageURL: URL?

        public init(
            anyFileExtensions: [String] = [],
            officialDownloadPageURL: URL? = nil
        ) {
            self.anyFileExtensions = anyFileExtensions
            self.officialDownloadPageURL = officialDownloadPageURL
        }
    }

    public init(
        id: String,
        emulatorName: String,
        title: String,
        relativeDirectoryFromHome: String,
        acceptedFilenames: [String],
        isRequired: Bool,
        options: Options = Options()
    ) {
        self.id = id
        self.emulatorName = emulatorName
        self.title = title
        self.relativeDirectoryFromHome = relativeDirectoryFromHome
        self.acceptedFilenames = acceptedFilenames
        self.anyFileExtensions = options.anyFileExtensions
        self.isRequired = isRequired
        self.officialDownloadPageURL = options.officialDownloadPageURL
    }
}

public enum BIOSCatalog {
    public static let all: [BIOSRequirement] = [
        BIOSRequirement(
            id: "duckstation-ps1",
            emulatorName: "DuckStation",
            title: "PlayStation 1 BIOS",
            relativeDirectoryFromHome: "Library/Application Support/DuckStation/bios",
            acceptedFilenames: ["scph5501.bin", "scph5500.bin", "scph5502.bin", "scph1001.bin", "PSXONPSP660.bin"],
            isRequired: true
        ),
        BIOSRequirement(
            id: "retroarch-ps1",
            emulatorName: "RetroArch",
            title: "PlayStation 1 BIOS (SwanStation / Beetle PSX)",
            relativeDirectoryFromHome: "Library/Application Support/RetroArch/system",
            acceptedFilenames: ["scph5501.bin", "scph5500.bin", "scph5502.bin"],
            isRequired: true
        ),
        BIOSRequirement(
            id: "pcsx2-ps2",
            emulatorName: "PCSX2",
            title: "PlayStation 2 BIOS",
            relativeDirectoryFromHome: "Library/Application Support/PCSX2/bios",
            acceptedFilenames: ["scph39001.bin", "scph70012.bin", "scph90001.bin"],
            isRequired: true,
            options: .init(anyFileExtensions: [".bin", ".rom"])
        ),
        BIOSRequirement(
            id: "rpcs3-ps3",
            emulatorName: "RPCS3",
            title: "PlayStation 3 固件 (PS3UPDAT.PUP)",
            relativeDirectoryFromHome: "Library/Application Support/rpcs3/dev_flash/vsh/etc",
            acceptedFilenames: ["version.txt", "PS3UPDAT.PUP"],
            isRequired: true,
            options: .init(officialDownloadPageURL: URL(string: "https://www.playstation.com/support/hardware/ps3/system-software/"))
        ),
        BIOSRequirement(
            id: "retroarch-saturn",
            emulatorName: "RetroArch",
            title: "Sega Saturn BIOS (Beetle Saturn)",
            relativeDirectoryFromHome: "Library/Application Support/RetroArch/system",
            acceptedFilenames: ["saturn_bios.bin", "sega_101.bin", "mpr-17933.bin"],
            isRequired: true
        ),
        BIOSRequirement(
            id: "flycast-dc",
            emulatorName: "Flycast",
            title: "Sega Dreamcast BIOS",
            relativeDirectoryFromHome: "Library/Application Support/Flycast/data",
            acceptedFilenames: ["dc_boot.bin"],
            isRequired: false
        ),
        BIOSRequirement(
            id: "retroarch-pcecd",
            emulatorName: "RetroArch",
            title: "PC Engine CD BIOS (Super CD-ROM²)",
            relativeDirectoryFromHome: "Library/Application Support/RetroArch/system",
            acceptedFilenames: ["syscard3.pce"],
            isRequired: false
        ),
        BIOSRequirement(
            id: "melonds-nds",
            emulatorName: "melonDS",
            title: "Nintendo DS BIOS / Firmware",
            relativeDirectoryFromHome: "Library/Application Support/melonDS",
            acceptedFilenames: ["bios7.bin", "bios9.bin", "firmware.bin"],
            isRequired: false
        ),
        BIOSRequirement(
            id: "retroarch-gba",
            emulatorName: "RetroArch",
            title: "Game Boy Advance BIOS",
            relativeDirectoryFromHome: "Library/Application Support/RetroArch/system",
            acceptedFilenames: ["gba_bios.bin"],
            isRequired: false
        )
    ]
}

public struct BIOSCheckResult: Sendable, Equatable, Identifiable {
    public var id: String { requirement.id }
    public let requirement: BIOSRequirement
    public let targetDirectoryURL: URL
    public let matchedFileURL: URL?

    public var isPresent: Bool { matchedFileURL != nil }

    public init(
        requirement: BIOSRequirement,
        targetDirectoryURL: URL,
        matchedFileURL: URL?
    ) {
        self.requirement = requirement
        self.targetDirectoryURL = targetDirectoryURL
        self.matchedFileURL = matchedFileURL
    }
}

public struct BIOSImportOutcome: Sendable, Equatable {
    public var importedCount: Int
    public var matchedTargets: [String]
    public var unmatchedFiles: [String]
    public var failures: [String]

    public init(
        importedCount: Int = 0,
        matchedTargets: [String] = [],
        unmatchedFiles: [String] = [],
        failures: [String] = []
    ) {
        self.importedCount = importedCount
        self.matchedTargets = matchedTargets
        self.unmatchedFiles = unmatchedFiles
        self.failures = failures
    }
}

public struct RetroArchCoreCheckResult: Sendable, Equatable, Identifiable {
    public var id: String { coreFilename }
    public let coreFilename: String
    public let displayName: String
    public let systemNames: [String]
    public let installedURL: URL?

    public var isInstalled: Bool { installedURL != nil }

    public init(
        coreFilename: String,
        displayName: String,
        systemNames: [String],
        installedURL: URL?
    ) {
        self.coreFilename = coreFilename
        self.displayName = displayName
        self.systemNames = systemNames
        self.installedURL = installedURL
    }
}

/// Inspects local emulator BIOS directories and RetroArch libretro cores,
/// and routes user-supplied BIOS files into the right folders.
public struct BIOSAndCoreAuditService: @unchecked Sendable {
    private let homeDirectory: URL
    private let biosRootDirectory: URL?
    private let fileManager: FileManager

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        biosRootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.homeDirectory = homeDirectory
        self.biosRootDirectory = biosRootDirectory?.standardizedFileURL
        self.fileManager = fileManager
    }

    // MARK: - BIOS Inspection & Import

    public func inspectBIOS(requirements: [BIOSRequirement] = BIOSCatalog.all) -> [BIOSCheckResult] {
        requirements.map { requirement in
            let dirURL = targetDirectoryURL(for: requirement)
            let nativeDirURL = homeDirectory.appendingPathComponent(requirement.relativeDirectoryFromHome, isDirectory: true)
            let matched = findMatchingBIOSFile(in: dirURL, for: requirement)
                ?? (biosRootDirectory != nil ? findMatchingBIOSFile(in: nativeDirURL, for: requirement) : nil)
            return BIOSCheckResult(
                requirement: requirement,
                targetDirectoryURL: dirURL,
                matchedFileURL: matched
            )
        }
    }

    public func targetDirectoryURL(for requirement: BIOSRequirement) -> URL {
        if let biosRootDirectory {
            return biosRootDirectory
        }
        return homeDirectory.appendingPathComponent(requirement.relativeDirectoryFromHome, isDirectory: true)
    }

    @discardableResult
    public func importBIOSFiles(_ sourceURLs: [URL], into requirement: BIOSRequirement) throws -> [URL] {
        let dirURL = targetDirectoryURL(for: requirement)
        if !fileManager.fileExists(atPath: dirURL.path) {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true)
        }

        var copied: [URL] = []
        for sourceURL in sourceURLs {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDir), !isDir.boolValue else {
                continue
            }
            let destinationURL = dirURL.appendingPathComponent(sourceURL.lastPathComponent, isDirectory: false)
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
            copied.append(destinationURL)
        }
        return copied
    }

    public func autoImportBIOSFiles(
        _ sourceURLs: [URL],
        requirements: [BIOSRequirement] = BIOSCatalog.all
    ) -> BIOSImportOutcome {
        var outcome = BIOSImportOutcome()
        var matchedTargetSet: Set<String> = []

        for sourceURL in sourceURLs {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDir), !isDir.boolValue else {
                continue
            }
            let lowerName = sourceURL.lastPathComponent.lowercased()
            let matchingReqs = requirements.filter { req in
                req.acceptedFilenames.contains { $0.lowercased() == lowerName }
            }

            if matchingReqs.isEmpty {
                outcome.unmatchedFiles.append(sourceURL.lastPathComponent)
                continue
            }

            var copiedAny = false
            for req in matchingReqs {
                do {
                    let copied = try importBIOSFiles([sourceURL], into: req)
                    if !copied.isEmpty {
                        copiedAny = true
                        matchedTargetSet.insert(req.id)
                    }
                } catch {
                    outcome.failures.append("\(sourceURL.lastPathComponent) → \(req.emulatorName): \(error.localizedDescription)")
                }
            }
            if copiedAny {
                outcome.importedCount += 1
            }
        }

        outcome.matchedTargets = matchedTargetSet.sorted()
        return outcome
    }

    private func findMatchingBIOSFile(in directory: URL, for requirement: BIOSRequirement) -> URL? {
        guard let entries = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let files = entries.filter { url in
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
        }

        let lowerAccepted = Set(requirement.acceptedFilenames.map { $0.lowercased() })
        if let exact = files
            .filter({ lowerAccepted.contains($0.lastPathComponent.lowercased()) })
            .sorted(by: { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending })
            .first {
            return exact
        }

        let lowerExts = Set(requirement.anyFileExtensions.map { $0.lowercased() })
        if !lowerExts.isEmpty {
            return files
                .filter { lowerExts.contains(".\($0.pathExtension.lowercased())") }
                .sorted(by: { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending })
                .first
        }

        return nil
    }

    // MARK: - RetroArch Cores Inspection

    public func retroArchCoreDirectories(findRules: FindRuleSet) -> [URL] {
        var dirs: [URL] = []
        var seen: Set<String> = []

        func appendUnique(_ url: URL) {
            let std = url.standardizedFileURL
            if !seen.contains(std.path) {
                seen.insert(std.path)
                dirs.append(std)
            }
        }

        for group in findRules.coreRules(named: "RETROARCH") where group.type == .corepath {
            for entry in group.entries {
                appendUnique(ESDEPaths.expandTilde(in: entry, homeDirectory: homeDirectory))
            }
        }

        if dirs.isEmpty {
            appendUnique(homeDirectory.appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true))
            appendUnique(URL(fileURLWithPath: "/Applications/RetroArch.app/Contents/Resources/cores", isDirectory: true))
        }

        return dirs
    }

    public func inspectRetroArchCores(
        systems: [GameSystem],
        findRules: FindRuleSet
    ) -> [RetroArchCoreCheckResult] {
        let builder = LaunchCommandBuilder(homeDirectory: homeDirectory)
        let coreDirs = retroArchCoreDirectories(findRules: findRules)

        var systemSetsByCore: [String: Set<String>] = [:]
        var displayNameByCore: [String: String] = [:]

        for system in systems {
            for command in system.commands {
                guard let coreFilename = extractRetroArchCoreFilename(from: command.template, builder: builder) else {
                    continue
                }
                systemSetsByCore[coreFilename, default: []].insert(system.fullName)
                if displayNameByCore[coreFilename] == nil {
                    displayNameByCore[coreFilename] = cleanCoreDisplayName(
                        commandLabel: command.label,
                        coreFilename: coreFilename
                    )
                }
            }
        }

        return systemSetsByCore.keys.sorted().map { filename in
            let installedURL = coreDirs
                .map { $0.appendingPathComponent(filename, isDirectory: false) }
                .first { fileManager.fileExists(atPath: $0.path) }
            let sysNames = (systemSetsByCore[filename] ?? []).sorted()
            return RetroArchCoreCheckResult(
                coreFilename: filename,
                displayName: displayNameByCore[filename] ?? filename,
                systemNames: sysNames,
                installedURL: installedURL
            )
        }
    }

    private func extractRetroArchCoreFilename(from template: String, builder: LaunchCommandBuilder) -> String? {
        let marker = "%CORE_RETROARCH%/"
        for token in builder.tokenize(template) {
            if let range = token.range(of: marker) {
                let candidate = String(token[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return nil
    }

    private func cleanCoreDisplayName(commandLabel: String, coreFilename: String) -> String {
        let trimmed = commandLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return coreFilename
            .replacingOccurrences(of: "_libretro.dylib", with: "")
            .replacingOccurrences(of: "_", with: " ")
    }
}
