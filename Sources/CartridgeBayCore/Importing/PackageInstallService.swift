import Foundation

/// Supported installable emulator package formats (games, updates, DLC, and license keys).
public enum EmulatorPackageKind: String, Sendable, Equatable, CaseIterable {
    case cia3DS
    case pkgPS3
    case rapPS3

    public var emulatorPlaceholderName: String {
        switch self {
        case .cia3DS:
            return "AZAHAR"
        case .pkgPS3, .rapPS3:
            return "RPCS3"
        }
    }

    public var targetEmulatorLabel: String {
        switch self {
        case .cia3DS:
            return "Azahar (3DS)"
        case .pkgPS3, .rapPS3:
            return "RPCS3 (PS3)"
        }
    }

    public var localizedReason: String {
        switch self {
        case .cia3DS:
            return CartridgeBayL10n.tr("package.reason.cia3ds", "3DS CIA 安装包（游戏 / 更新 / DLC），将通过 Azahar 安装")
        case .pkgPS3:
            return CartridgeBayL10n.tr("package.reason.pkgps3", "PS3 PKG 安装包（游戏 / 更新 / DLC），将通过 RPCS3 安装")
        case .rapPS3:
            return CartridgeBayL10n.tr("package.reason.rapps3", "PS3 RAP 授权文件，将复制到 RPCS3 exdata 目录")
        }
    }

    public var fileExtension: String {
        switch self {
        case .cia3DS:
            return "cia"
        case .pkgPS3:
            return "pkg"
        case .rapPS3:
            return "rap"
        }
    }
}

/// Resolved installation action for a single emulator package file.
public struct PackageInstallPlan: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case cliInstall(executableURL: URL, arguments: [String])
        case copyFile(destinationURL: URL)
    }

    public let fileURL: URL
    public let kind: EmulatorPackageKind
    public let action: Action

    public init(fileURL: URL, kind: EmulatorPackageKind, action: Action) {
        self.fileURL = fileURL.standardizedFileURL
        self.kind = kind
        self.action = action
    }
}

public enum PackageInstallError: Error, LocalizedError, Equatable {
    case unsupportedPackage(String)
    case emulatorNotFound(emulatorName: String, searchedPaths: [String])
    case installCommandFailed(fileName: String, emulatorName: String, exitCode: Int32, detail: String)
    case fileOperationFailed(fileName: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedPackage(let fileName):
            return CartridgeBayL10n.fmt("error.package.unsupported", "不支持的安装包格式：%@", fileName)
        case .emulatorNotFound(let emulatorName, let searchedPaths):
            let hint = searchedPaths.prefix(4).joined(separator: "\n")
            return CartridgeBayL10n.fmt(
                "error.package.emulatorNotFound",
                "未找到用于安装此包的模拟器 %@，请先在「模拟器」中心安装。\n已查找：\n%@",
                emulatorName,
                hint
            )
        case .installCommandFailed(let fileName, let emulatorName, let exitCode, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return CartridgeBayL10n.fmt(
                    "error.package.commandFailed",
                    "使用 %@ 安装 %@ 失败（退出码 %d）。",
                    emulatorName,
                    fileName,
                    exitCode
                )
            }
            return CartridgeBayL10n.fmt(
                "error.package.commandFailedDetail",
                "使用 %@ 安装 %@ 失败（退出码 %d）：\n%@",
                emulatorName,
                fileName,
                exitCode,
                trimmed
            )
        case .fileOperationFailed(let fileName, let reason):
            return CartridgeBayL10n.fmt("error.package.fileFailed", "安装 %@ 失败：%@", fileName, reason)
        }
    }
}

public struct PackageInstallOutcome: Sendable, Equatable {
    public var installedFiles: [String]
    public var failures: [ImportFailure]

    public init(installedFiles: [String] = [], failures: [ImportFailure] = []) {
        self.installedFiles = installedFiles
        self.failures = failures
    }
}

/// Plans and executes installation of 3DS `.cia` and PS3 `.pkg` / `.rap` packages into standalone emulators.
public struct PackageInstallService: Sendable {
    public let homeDirectory: URL
    public let additionalAppDirectories: [URL]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        additionalAppDirectories: [URL] = []
    ) {
        self.homeDirectory = homeDirectory.standardizedFileURL
        self.additionalAppDirectories = additionalAppDirectories.map(\.standardizedFileURL)
    }

    public static func packageKind(for url: URL) -> EmulatorPackageKind? {
        switch url.pathExtension.lowercased() {
        case "cia":
            return .cia3DS
        case "pkg":
            return .pkgPS3
        case "rap":
            return .rapPS3
        default:
            return nil
        }
    }

    public static func isInstallablePackage(_ url: URL) -> Bool {
        packageKind(for: url) != nil
    }

    public func rpcs3ExdataDirectory() -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/rpcs3/dev_hdd0/home/00000001/exdata", isDirectory: true)
            .standardizedFileURL
    }

    public func rpcs3GamesDirectory() -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/rpcs3/dev_hdd0/game", isDirectory: true)
            .standardizedFileURL
    }

    /// Scans RPCS3's `dev_hdd0/game/<TITLE_ID>/USRDIR/EBOOT.BIN` for installed PSN game titles.
    /// DLC-only packages without an `EBOOT.BIN` are naturally excluded.
    public func discoverRPCS3InstalledGameEboots(
        fileManager: FileManager = .default
    ) -> [String: (ebootURL: URL, modifiedAt: Date)] {
        let base = rpcs3GamesDirectory()
        guard let titleDirs = try? fileManager.contentsOfDirectory(
            at: base,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }

        var result: [String: (ebootURL: URL, modifiedAt: Date)] = [:]
        for titleDir in titleDirs {
            let eboot = titleDir
                .appendingPathComponent("USRDIR", isDirectory: true)
                .appendingPathComponent("EBOOT.BIN", isDirectory: false)
                .standardizedFileURL
            guard fileManager.fileExists(atPath: eboot.path) else { continue }
            let values = try? eboot.resourceValues(forKeys: [.contentModificationDateKey])
            let modified = values?.contentModificationDate ?? .distantPast
            result[titleDir.lastPathComponent.uppercased()] = (eboot, modified)
        }
        return result
    }

    public func azaharNintendo3DSDirectory() -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/Azahar/sdmc/Nintendo 3DS", isDirectory: true)
            .standardizedFileURL
    }

    /// Scans Azahar's virtual SD card for installed full 3DS game titles (`title/00040000/<titleID>/content/*.app`).
    /// Updates (`0004000e`) and DLC (`0004008c`) are intentionally excluded so they do not clutter the game library.
    public func discoverAzaharInstalledGameApps(
        fileManager: FileManager = .default
    ) -> [String: (appURL: URL, modifiedAt: Date)] {
        let base = azaharNintendo3DSDirectory()
        guard let enumerator = fileManager.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }

        var bestByTitle: [String: (appURL: URL, size: Int64, modifiedAt: Date)] = [:]
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "app" else { continue }
            let components = url.pathComponents
            // Expect .../title/00040000/<titleID>/content/<file>.app
            guard components.count >= 5,
                  components[components.count - 2].lowercased() == "content",
                  components[components.count - 4].lowercased() == "00040000" else {
                continue
            }
            let titleID = components[components.count - 3].lowercased()
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }
            let size = Int64(values?.fileSize ?? 0)
            let modified = values?.contentModificationDate ?? .distantPast

            if let existing = bestByTitle[titleID] {
                if size > existing.size {
                    bestByTitle[titleID] = (url.standardizedFileURL, size, modified)
                }
            } else {
                bestByTitle[titleID] = (url.standardizedFileURL, size, modified)
            }
        }

        var result: [String: (appURL: URL, modifiedAt: Date)] = [:]
        for (titleID, info) in bestByTitle {
            result[titleID] = (info.appURL, info.modifiedAt)
        }
        return result
    }

    public func buildPlan(
        for fileURL: URL,
        findRules: FindRuleSet,
        commandBuilder: LaunchCommandBuilder? = nil
    ) throws -> PackageInstallPlan {
        let stdURL = fileURL.standardizedFileURL
        guard let kind = Self.packageKind(for: stdURL) else {
            throw PackageInstallError.unsupportedPackage(stdURL.lastPathComponent)
        }

        let builder = commandBuilder ?? LaunchCommandBuilder(
            homeDirectory: homeDirectory,
            additionalAppDirectories: additionalAppDirectories
        )

        switch kind {
        case .cia3DS:
            do {
                let exe = try builder.resolveEmulatorExecutable(named: kind.emulatorPlaceholderName, findRules: findRules)
                return PackageInstallPlan(
                    fileURL: stdURL,
                    kind: kind,
                    action: .cliInstall(executableURL: exe, arguments: ["-i", stdURL.path])
                )
            } catch let error as LaunchCommandError {
                if case .emulatorNotFound(_, let searched) = error {
                    throw PackageInstallError.emulatorNotFound(emulatorName: kind.targetEmulatorLabel, searchedPaths: searched)
                }
                throw error
            }

        case .pkgPS3:
            do {
                let exe = try builder.resolveEmulatorExecutable(named: kind.emulatorPlaceholderName, findRules: findRules)
                return PackageInstallPlan(
                    fileURL: stdURL,
                    kind: kind,
                    action: .cliInstall(executableURL: exe, arguments: ["--installpkg", stdURL.path])
                )
            } catch let error as LaunchCommandError {
                if case .emulatorNotFound(_, let searched) = error {
                    throw PackageInstallError.emulatorNotFound(emulatorName: kind.targetEmulatorLabel, searchedPaths: searched)
                }
                throw error
            }

        case .rapPS3:
            let dest = rpcs3ExdataDirectory().appendingPathComponent(stdURL.lastPathComponent, isDirectory: false)
            return PackageInstallPlan(
                fileURL: stdURL,
                kind: kind,
                action: .copyFile(destinationURL: dest)
            )
        }
    }

    public func install(
        fileURL: URL,
        findRules: FindRuleSet,
        fileManager: FileManager = .default,
        commandBuilder: LaunchCommandBuilder? = nil,
        threeDSROMDirectory: URL? = nil,
        ps3ROMDirectory: URL? = nil
    ) throws {
        let plan = try buildPlan(for: fileURL, findRules: findRules, commandBuilder: commandBuilder)

        switch plan.action {
        case .copyFile(let destinationURL):
            do {
                let parent = destinationURL.deletingLastPathComponent()
                if !fileManager.fileExists(atPath: parent.path) {
                    try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
                }
                if destinationURL.standardizedFileURL == plan.fileURL.standardizedFileURL {
                    return
                }
                if fileManager.fileExists(atPath: destinationURL.path) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.copyItem(at: plan.fileURL, to: destinationURL)
            } catch {
                throw PackageInstallError.fileOperationFailed(
                    fileName: plan.fileURL.lastPathComponent,
                    reason: error.localizedDescription
                )
            }

        case .cliInstall(let executableURL, let arguments):
            let before3DS = plan.kind == .cia3DS
                ? discoverAzaharInstalledGameApps(fileManager: fileManager)
                : [:]
            let beforePS3 = plan.kind == .pkgPS3
                ? discoverRPCS3InstalledGameEboots(fileManager: fileManager)
                : [:]
            let startTime = Date()

            try runInstallerProcess(
                executableURL: executableURL,
                arguments: arguments,
                fileURL: plan.fileURL,
                kind: plan.kind
            )

            if plan.kind == .cia3DS, let romDir = threeDSROMDirectory {
                let afterApps = discoverAzaharInstalledGameApps(fileManager: fileManager)
                let targetAppURL = Self.resolveInstalledTitleTarget(
                    before: before3DS.mapValues { ($0.appURL, $0.modifiedAt) },
                    after: afterApps.mapValues { ($0.appURL, $0.modifiedAt) },
                    installedAfter: startTime.addingTimeInterval(-2)
                )
                if let targetAppURL {
                    try? linkInstalledGameEntry(
                        targetAppURL,
                        namedAfter: plan.fileURL,
                        linkExtension: "app",
                        into: romDir,
                        fileManager: fileManager
                    )
                }
            } else if plan.kind == .pkgPS3, let romDir = ps3ROMDirectory {
                let afterEboots = discoverRPCS3InstalledGameEboots(fileManager: fileManager)
                let targetEbootURL = Self.resolveInstalledTitleTarget(
                    before: beforePS3.mapValues { ($0.ebootURL, $0.modifiedAt) },
                    after: afterEboots.mapValues { ($0.ebootURL, $0.modifiedAt) },
                    installedAfter: startTime.addingTimeInterval(-2)
                )
                if let targetEbootURL {
                    try? linkInstalledGameEntry(
                        targetEbootURL,
                        namedAfter: plan.fileURL,
                        linkExtension: "ps3",
                        into: romDir,
                        fileManager: fileManager
                    )
                }
            }
        }
    }

    private static func resolveInstalledTitleTarget(
        before: [String: (url: URL, modifiedAt: Date)],
        after: [String: (url: URL, modifiedAt: Date)],
        installedAfter threshold: Date
    ) -> URL? {
        // 1. Prefer a brand-new Title ID not present before installation.
        let added = after.filter { before[$0.key] == nil }
        if let newestAdded = added.values.max(by: { $0.modifiedAt < $1.modifiedAt }) {
            return newestAdded.url
        }
        // 2. Otherwise (re-installing an existing package), pick the title modified during this install.
        let updated = after.values.filter { $0.modifiedAt >= threshold }
        return updated.max(by: { $0.modifiedAt < $1.modifiedAt })?.url
    }

    private func linkInstalledGameEntry(
        _ installedTargetURL: URL,
        namedAfter packageURL: URL,
        linkExtension: String,
        into romDirectory: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: romDirectory, withIntermediateDirectories: true)
        let stem = packageURL.deletingPathExtension().lastPathComponent
        let linkURL = romDirectory.appendingPathComponent("\(stem).\(linkExtension)", isDirectory: false)
        if (try? fileManager.attributesOfItem(atPath: linkURL.path)) != nil {
            try fileManager.removeItem(at: linkURL)
        }
        try fileManager.createSymbolicLink(at: linkURL, withDestinationURL: installedTargetURL)
    }

    /// Installs multiple package files, placing `.rap` license keys before `.pkg` packages.
    public func install(
        files: [URL],
        findRules: FindRuleSet,
        fileManager: FileManager = .default,
        threeDSROMDirectory: URL? = nil,
        ps3ROMDirectory: URL? = nil
    ) -> PackageInstallOutcome {
        let ordered = files.sorted { lhs, rhs in
            let lIsRap = Self.packageKind(for: lhs) == .rapPS3
            let rIsRap = Self.packageKind(for: rhs) == .rapPS3
            if lIsRap != rIsRap {
                return lIsRap
            }
            return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
        }

        var outcome = PackageInstallOutcome()
        for url in ordered {
            do {
                try install(
                    fileURL: url,
                    findRules: findRules,
                    fileManager: fileManager,
                    threeDSROMDirectory: threeDSROMDirectory,
                    ps3ROMDirectory: ps3ROMDirectory
                )
                outcome.installedFiles.append(url.lastPathComponent)
            } catch {
                outcome.failures.append(
                    ImportFailure(fileName: url.lastPathComponent, reason: error.localizedDescription)
                )
            }
        }
        return outcome
    }

    private func runInstallerProcess(
        executableURL: URL,
        arguments: [String],
        fileURL: URL,
        kind: EmulatorPackageKind
    ) throws {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw PackageInstallError.fileOperationFailed(
                fileName: fileURL.lastPathComponent,
                reason: error.localizedDescription
            )
        }

        // Drain stdout and stderr concurrently to EOF before waitUntilExit() to avoid 64 KB pipe deadlocks.
        var errData = Data()
        let stderrGroup = DispatchGroup()
        stderrGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            stderrGroup.leave()
        }

        _ = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        stderrGroup.wait()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            var detail = String(decoding: errData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.count > 600 {
                detail = String(detail.suffix(600))
            }
            if kind == .cia3DS {
                let hint = CartridgeBayL10n.tr(
                    "error.package.ciaHint",
                    "请确认 CIA 文件已解密；若当前版本 Azahar 不支持命令行安装，请在 Azahar 中使用 File → Install CIA 安装。"
                )
                detail = detail.isEmpty ? hint : "\(detail)\n\(hint)"
            }
            throw PackageInstallError.installCommandFailed(
                fileName: fileURL.lastPathComponent,
                emulatorName: kind.targetEmulatorLabel,
                exitCode: process.terminationStatus,
                detail: detail
            )
        }
    }
}
