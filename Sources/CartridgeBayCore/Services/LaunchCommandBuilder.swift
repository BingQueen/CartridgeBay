import Foundation

/// Fully resolved external emulator invocation ready for `Foundation.Process`.
public struct LaunchCommand: Sendable, Equatable {
    public let executableURL: URL
    public let arguments: [String]
    public let workingDirectoryURL: URL?
    public let emulatorLabel: String
    /// Label of the originally preferred command when it was unavailable and another command was used instead.
    public let fallbackFromLabel: String?

    public init(
        executableURL: URL,
        arguments: [String],
        workingDirectoryURL: URL? = nil,
        emulatorLabel: String,
        fallbackFromLabel: String? = nil
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.workingDirectoryURL = workingDirectoryURL
        self.emulatorLabel = emulatorLabel
        self.fallbackFromLabel = fallbackFromLabel
    }

    func withFallback(from label: String) -> LaunchCommand {
        LaunchCommand(
            executableURL: executableURL,
            arguments: arguments,
            workingDirectoryURL: workingDirectoryURL,
            emulatorLabel: emulatorLabel,
            fallbackFromLabel: label
        )
    }
}

public enum LaunchCommandError: Error, LocalizedError, Equatable {
    case noCommandConfigured(system: String)
    case emptyCommand
    case emulatorNotFound(placeholder: String, searchedPaths: [String])
    case coreNotFound(placeholder: String, coreName: String, searchedPaths: [String])

    public var errorDescription: String? {
        switch self {
        case .noCommandConfigured(let system):
            return CartridgeBayL10n.fmt("error.launch.noCommand", "机种「%@」没有配置模拟器启动命令。", system)
        case .emptyCommand:
            return CartridgeBayL10n.tr("error.launch.emptyCommand", "所选模拟器的启动命令为空。")
        case .emulatorNotFound(let placeholder, let searchedPaths):
            let name = placeholder
                .replacingOccurrences(of: "%EMULATOR_", with: "")
                .replacingOccurrences(of: "%", with: "")
            let hint = searchedPaths.prefix(4).joined(separator: "\n")
            return CartridgeBayL10n.fmt(
                "error.launch.emulatorNotFound",
                "未找到模拟器 %@，请先在「模拟器」中心安装。\n已查找：\n%@",
                name,
                hint
            )
        case .coreNotFound(_, let coreName, let searchedPaths):
            let hint = searchedPaths.prefix(4).joined(separator: "\n")
            return CartridgeBayL10n.fmt(
                "error.launch.coreNotFound",
                "未找到 RetroArch 核心「%@」。可在 RetroArch → 在线更新 → 核心下载器中下载，或在「模拟器 → 核心与 BIOS」中一键下载。\n已查找：\n%@",
                coreName,
                hint
            )
        }
    }
}

/// Resolves ES-DE command templates (`%EMULATOR_*%`, `%CORE_*%`, `%ROM%`, etc.) into executable invocations.
public struct LaunchCommandBuilder {
    public typealias PathCheck = (String) -> Bool

    public let homeDirectory: URL
    public let searchPaths: [String]
    public let additionalAppDirectories: [URL]
    public let fileExists: PathCheck
    public let isDirectory: PathCheck

    private static let controlDirectives: Set<String> = [
        "%RUNINBACKGROUND%",
        "%ENABLESHORTCUTS%",
        "%HIDEWINDOW%",
        "%INJECT%"
    ]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        searchPaths: [String]? = nil,
        additionalAppDirectories: [URL] = [],
        fileExists: @escaping PathCheck = { FileManager.default.fileExists(atPath: $0) },
        isDirectory: @escaping PathCheck = { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
    ) {
        self.homeDirectory = homeDirectory
        self.additionalAppDirectories = additionalAppDirectories.map(\.standardizedFileURL)
        if let searchPaths {
            self.searchPaths = searchPaths
        } else {
            let envPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
            var paths = envPath.split(separator: ":").map(String.init)
            for extra in ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"] where !paths.contains(extra) {
                paths.append(extra)
            }
            self.searchPaths = paths
        }
        self.fileExists = fileExists
        self.isDirectory = isDirectory
    }

    public func build(
        for game: GameEntry,
        system: GameSystem,
        findRules: FindRuleSet,
        paths: ESDEPaths,
        commandOverride: EmulatorCommand? = nil
    ) throws -> LaunchCommand {
        if let commandOverride {
            return try build(command: commandOverride, for: game, findRules: findRules, paths: paths)
        }
        guard let preferred = system.defaultCommand(preferredLabel: game.altEmulator) else {
            throw LaunchCommandError.noCommandConfigured(system: system.fullName)
        }

        do {
            return try build(command: preferred, for: game, findRules: findRules, paths: paths)
        } catch let primaryError as LaunchCommandError {
            // Only missing emulators / cores are recoverable by trying the system's alternative commands
            // (e.g. a different RetroArch core or a standalone emulator that is actually installed).
            switch primaryError {
            case .emulatorNotFound, .coreNotFound:
                break
            case .noCommandConfigured, .emptyCommand:
                throw primaryError
            }
            for candidate in system.commands where candidate != preferred {
                if let resolved = try? build(command: candidate, for: game, findRules: findRules, paths: paths) {
                    return resolved.withFallback(from: preferred.label)
                }
            }
            throw primaryError
        }
    }

    /// Resolves a `%EMULATOR_<NAME>%` placeholder name (e.g. `AZAHAR`, `RPCS3`) to an executable on disk.
    public func resolveEmulatorExecutable(named name: String, findRules: FindRuleSet) throws -> URL {
        try resolveEmulator(name: name, findRules: findRules)
    }

    private func build(
        command: EmulatorCommand,
        for game: GameEntry,
        findRules: FindRuleSet,
        paths: ESDEPaths
    ) throws -> LaunchCommand {
        let rawTokens = tokenize(command.template)
        guard !rawTokens.isEmpty else {
            throw LaunchCommandError.emptyCommand
        }

        var workingDirToken: String?
        var resolvedTokens: [String] = []
        var firstExecutableURL: URL?

        // For installed PS3 PSN `.pkg` games linked as `<Game>.ps3` -> `.../USRDIR/EBOOT.BIN`,
        // pass the resolved `EBOOT.BIN` path directly so RPCS3 boots the game reliably.
        var launchROMURL = game.romURL
        if launchROMURL.pathExtension.lowercased() == "ps3",
           let values = try? launchROMURL.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            let resolved = launchROMURL.resolvingSymlinksInPath()
            if resolved.lastPathComponent.uppercased() == "EBOOT.BIN" {
                launchROMURL = resolved
            }
        }
        let romPath = launchROMURL.path
        let romDir = launchROMURL.deletingLastPathComponent().path
        let romFilename = launchROMURL.lastPathComponent
        let baseName = game.romURL.deletingPathExtension().lastPathComponent
        let fileInDir = game.relativePath

        let expansionContext = TokenExpansionContext(
            romPath: romPath,
            romDir: romDir,
            romFilename: romFilename,
            baseName: baseName,
            fileInDir: fileInDir,
            romsRoot: paths.romsDirectory.path,
            esdeRoot: paths.esdeDataDirectory.path
        )

        for token in rawTokens {
            let upperToken = token.uppercased()
            if Self.controlDirectives.contains(upperToken) || upperToken.hasPrefix("%INJECT%=") {
                continue
            }
            if upperToken.hasPrefix("%STARTDIR%=") {
                workingDirToken = String(token.dropFirst("%STARTDIR%=".count))
                continue
            }

            let expanded = try expandToken(
                token,
                context: expansionContext,
                findRules: findRules,
                resolvedExecutable: &firstExecutableURL
            )

            if !expanded.isEmpty {
                resolvedTokens.append(expanded)
            }
        }

        guard let rawExecutable = resolvedTokens.first else {
            throw LaunchCommandError.emptyCommand
        }

        let executableURL: URL
        if let firstExecutableURL {
            executableURL = firstExecutableURL
        } else {
            executableURL = resolveExecutable(from: ESDEPaths.expandTilde(in: rawExecutable, homeDirectory: homeDirectory))
        }

        let emuDir = executableURL.deletingLastPathComponent().path
        let arguments = resolvedTokens.dropFirst().map { arg in
            arg
                .replacingOccurrences(of: "%EMUDIR%", with: emuDir)
                .replacingOccurrences(of: "%GAMEDIR%", with: romDir)
        }
        let workingDirectoryURL = workingDirToken.map { rawDir in
            let replaced = rawDir
                .replacingOccurrences(of: "%EMUDIR%", with: emuDir)
                .replacingOccurrences(of: "%ROMDIR%", with: romDir)
                .replacingOccurrences(of: "%GAMEDIR%", with: romDir)
                .replacingOccurrences(of: "%ROMPATH%", with: paths.romsDirectory.path)
                .replacingOccurrences(of: "%ESPATH%", with: paths.esdeDataDirectory.path)
            return ESDEPaths.expandTilde(in: replaced, homeDirectory: homeDirectory)
        }

        return LaunchCommand(
            executableURL: executableURL,
            arguments: arguments,
            workingDirectoryURL: workingDirectoryURL,
            emulatorLabel: command.label
        )
    }

    /// Checks whether an emulator command's executable can be located on disk.
    public func isEmulatorAvailable(for command: EmulatorCommand, findRules: FindRuleSet) -> Bool {
        let tokens = tokenize(command.template)
        for token in tokens {
            let upper = token.uppercased()
            if Self.controlDirectives.contains(upper) || upper.hasPrefix("%STARTDIR%=") || upper.hasPrefix("%INJECT%=") {
                continue
            }
            if let placeholderName = extractPlaceholderName(in: token, prefix: "%EMULATOR_") {
                return (try? resolveEmulator(name: placeholderName, findRules: findRules)) != nil
            }
            let expanded = ESDEPaths.expandTilde(in: token, homeDirectory: homeDirectory)
            return fileExists(resolveExecutable(from: expanded).path)
        }
        return false
    }

    /// Splits a command string into tokens respecting single quotes, double quotes, and backslash escapes.
    public func tokenize(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        var isEscaping = false
        var hasContent = false

        for ch in input {
            if isEscaping {
                current.append(ch)
                isEscaping = false
                hasContent = true
                continue
            }

            if ch == "\\" && quote != "'" {
                isEscaping = true
                hasContent = true
                continue
            }

            if let activeQuote = quote {
                if ch == activeQuote {
                    quote = nil
                } else {
                    current.append(ch)
                    hasContent = true
                }
                continue
            }

            if ch == "\"" || ch == "'" {
                quote = ch
                hasContent = true
                continue
            }

            if ch.isWhitespace {
                if hasContent {
                    tokens.append(current)
                    current = ""
                    hasContent = false
                }
                continue
            }

            current.append(ch)
            hasContent = true
        }

        if isEscaping {
            current.append("\\")
        }
        if hasContent {
            tokens.append(current)
        }
        return tokens
    }

    private struct TokenExpansionContext {
        let romPath: String
        let romDir: String
        let romFilename: String
        let baseName: String
        let fileInDir: String
        let romsRoot: String
        let esdeRoot: String
    }

    private func expandToken(
        _ token: String,
        context: TokenExpansionContext,
        findRules: FindRuleSet,
        resolvedExecutable: inout URL?
    ) throws -> String {
        var value = token

        if let emuName = extractPlaceholderName(in: value, prefix: "%EMULATOR_") {
            let executable = try resolveEmulator(name: emuName, findRules: findRules)
            let placeholder = "%EMULATOR_\(emuName)%"
            if value == placeholder && resolvedExecutable == nil {
                resolvedExecutable = executable
            }
            value = value.replacingOccurrences(of: placeholder, with: executable.path)
        }

        if let coreName = extractPlaceholderName(in: value, prefix: "%CORE_") {
            let placeholder = "%CORE_\(coreName)%"
            let resolvedCore = try resolveCoreToken(value, placeholder: placeholder, coreSetName: coreName, findRules: findRules)
            value = resolvedCore
        }

        let replacements: [(String, String)] = [
            ("%ROMRAW%", context.romPath),
            ("%ROM%", context.romPath),
            ("%BASENAME%", context.baseName),
            ("%ROMFILENAME%", context.romFilename),
            ("%ROMDIR%", context.romDir),
            ("%FILEINDIR%", context.fileInDir),
            ("%ROMPATH%", context.romsRoot),
            ("%ESPATH%", context.esdeRoot)
        ]
        for (placeholder, replacement) in replacements {
            value = value.replacingOccurrences(of: placeholder, with: replacement)
        }

        return value
    }

    private func extractPlaceholderName(in token: String, prefix: String) -> String? {
        guard let startRange = token.range(of: prefix) else {
            return nil
        }
        let remainder = token[startRange.upperBound...]
        guard let endIndex = remainder.firstIndex(of: "%") else {
            return nil
        }
        let name = String(remainder[..<endIndex])
        return name.isEmpty ? nil : name
    }

    private func resolveEmulator(name: String, findRules: FindRuleSet) throws -> URL {
        let placeholder = "%EMULATOR_\(name)%"
        let groups = findRules.emulatorRules(named: name)
        var searched: [String] = []

        // Priority 1: Check bundled apps & portable emulators directories for matching `.app` bundles
        // (including versioned bundle names such as `PCSX2-v2.2.0.app`).
        if !additionalAppDirectories.isEmpty {
            let candidateAppNames = Self.extractAppBundleNames(from: groups)
            let basePrefixes = candidateAppNames.map {
                URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent.lowercased()
            }.filter { !$0.isEmpty }

            for directory in additionalAppDirectories {
                for appName in candidateAppNames {
                    let appURL = directory.appendingPathComponent(appName, isDirectory: true)
                    searched.append(appURL.path)
                    if fileExists(appURL.path) {
                        return resolveExecutable(from: appURL)
                    }
                }
                if let entries = try? FileManager.default.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) {
                    let versioned = entries
                        .filter { $0.pathExtension.lowercased() == "app" }
                        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
                        .first { url in
                            let baseName = url.deletingPathExtension().lastPathComponent.lowercased()
                            return basePrefixes.contains { prefix in
                                baseName.hasPrefix(prefix + "-")
                                    || baseName.hasPrefix(prefix + " ")
                                    || baseName.hasPrefix(prefix + "_")
                            }
                        }
                    if let versioned {
                        searched.append(versioned.path)
                        return resolveExecutable(from: versioned)
                    }
                }
            }
        }

        for group in groups {
            switch group.type {
            case .staticpath:
                for entry in group.entries {
                    let candidateURL = ESDEPaths.expandTilde(in: entry, homeDirectory: homeDirectory)
                    searched.append(candidateURL.path)
                    if fileExists(candidateURL.path) {
                        return resolveExecutable(from: candidateURL)
                    }
                }
            case .systempath:
                for entry in group.entries {
                    if entry.hasPrefix("/") || entry.hasPrefix("~/") {
                        let candidateURL = ESDEPaths.expandTilde(in: entry, homeDirectory: homeDirectory)
                        searched.append(candidateURL.path)
                        if fileExists(candidateURL.path) {
                            return resolveExecutable(from: candidateURL)
                        }
                        continue
                    }
                    for dir in searchPaths {
                        let candidate = URL(fileURLWithPath: dir).appendingPathComponent(entry)
                        searched.append(candidate.path)
                        if fileExists(candidate.path) && !isDirectory(candidate.path) {
                            return candidate
                        }
                    }
                }
            case .corepath, .other:
                continue
            }
        }

        throw LaunchCommandError.emulatorNotFound(placeholder: placeholder, searchedPaths: searched)
    }

    private static func extractAppBundleNames(from groups: [FindRuleGroup]) -> [String] {
        var names: [String] = []
        var seen: Set<String> = []
        for group in groups {
            for entry in group.entries {
                let components = entry.split(separator: "/")
                for component in components where component.lowercased().hasSuffix(".app") {
                    let name = String(component)
                    if seen.insert(name.lowercased()).inserted {
                        names.append(name)
                    }
                }
            }
        }
        return names
    }

    private func resolveCoreToken(
        _ token: String,
        placeholder: String,
        coreSetName: String,
        findRules: FindRuleSet
    ) throws -> String {
        let groups = findRules.coreRules(named: coreSetName)
        var candidateDirs: [URL] = []
        for group in groups where group.type == .corepath {
            for entry in group.entries {
                candidateDirs.append(ESDEPaths.expandTilde(in: entry, homeDirectory: homeDirectory))
            }
        }

        // Extract suffix after placeholder, e.g. "/snes9x_libretro.dylib"
        guard let range = token.range(of: placeholder) else {
            return token
        }
        let prefix = String(token[..<range.lowerBound])
        let suffix = String(token[range.upperBound...])
        let trimmedRelative = suffix.hasPrefix("/") ? String(suffix.dropFirst()) : suffix

        var searched: [String] = []
        if !trimmedRelative.isEmpty {
            for dir in candidateDirs {
                let fullURL = dir.appendingPathComponent(trimmedRelative)
                searched.append(fullURL.path)
                if fileExists(fullURL.path) {
                    return prefix + fullURL.path
                }
            }
            throw LaunchCommandError.coreNotFound(
                placeholder: placeholder,
                coreName: trimmedRelative,
                searchedPaths: searched
            )
        } else {
            for dir in candidateDirs {
                searched.append(dir.path)
                if fileExists(dir.path) {
                    return prefix + dir.path
                }
            }
            throw LaunchCommandError.coreNotFound(
                placeholder: placeholder,
                coreName: coreSetName,
                searchedPaths: searched
            )
        }
    }

    /// Resolves a macOS `.app` bundle directory to its internal executable binary when available.
    public func resolveExecutable(from url: URL) -> URL {
        if url.pathExtension.lowercased() == "app" && isDirectory(url.path) {
            if let bundleExecutable = Bundle(url: url)?.executableURL,
               fileExists(bundleExecutable.path) {
                return bundleExecutable
            }
            let appBaseName = url.deletingPathExtension().lastPathComponent
            let fallbackBinary = url
                .appendingPathComponent("Contents", isDirectory: true)
                .appendingPathComponent("MacOS", isDirectory: true)
                .appendingPathComponent(appBaseName, isDirectory: false)
            if fileExists(fallbackBinary.path) {
                return fallbackBinary
            }
            return fallbackBinary
        }
        return url
    }
}
