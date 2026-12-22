import Foundation

public enum EmulatorInstallError: Error, LocalizedError, Equatable {
    case noDirectDownloadURL(String)
    case downloadFailed(String)
    case extractionFailed(String)
    case appBundleNotFoundInArchive
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noDirectDownloadURL(let name):
            return "\(name) 暂无直链安装包，请点击前往官网手动下载。"
        case .downloadFailed(let reason):
            return "下载失败：\(reason)"
        case .extractionFailed(let reason):
            return "解压或挂载镜像失败：\(reason)"
        case .appBundleNotFoundInArchive:
            return "下载的安装包内未找到 .app 应用。"
        case .installFailed(let reason):
            return "安装失败：\(reason)"
        }
    }
}

public struct EmulatorInstallResult: Sendable, Equatable {
    public let installedAppURL: URL
    public let installedVersion: String?

    public init(installedAppURL: URL, installedVersion: String?) {
        self.installedAppURL = installedAppURL
        self.installedVersion = installedVersion
    }
}

/// Downloads macOS emulator archives (`.dmg`, `.zip`, `.tar.xz`, `.tar.gz`), extracts the `.app`
/// bundle, installs it safely into `/Applications` (or `~/Applications`), and clears quarantine flags.
public struct EmulatorInstaller: Sendable {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func install(status: EmulatorStatus) async throws -> EmulatorInstallResult {
        guard let downloadURL = status.directDownloadURL else {
            throw EmulatorInstallError.noDirectDownloadURL(status.descriptor.displayName)
        }

        let stagingRoot = fileManager.temporaryDirectory
            .appendingPathComponent("retromac-install-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
        defer {
            try? fileManager.removeItem(at: stagingRoot)
        }

        // 1. Download archive to staging directory
        let (tempFileURL, response): (URL, URLResponse)
        do {
            var request = URLRequest(url: downloadURL)
            request.timeoutInterval = 300
            request.setValue("RetroMac", forHTTPHeaderField: "User-Agent")
            (tempFileURL, response) = try await URLSession.shared.download(for: request)
        } catch {
            throw EmulatorInstallError.downloadFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw EmulatorInstallError.downloadFailed("HTTP \(http.statusCode)")
        }

        let archiveName = response.suggestedFilename ?? downloadURL.lastPathComponent
        let archiveURL = stagingRoot.appendingPathComponent(archiveName.isEmpty ? "archive.dmg" : archiveName)
        if fileManager.fileExists(atPath: archiveURL.path) {
            try? fileManager.removeItem(at: archiveURL)
        }
        try fileManager.moveItem(at: tempFileURL, to: archiveURL)

        // 2. Extract / mount and stage the .app bundle
        let stagedAppURL = try extractAppBundle(
            from: archiveURL,
            preferredNames: status.descriptor.appBundleNames,
            stagingRoot: stagingRoot
        )

        // 3. Choose writable Applications target
        let targetDir = preferredApplicationsDirectory()
        if !fileManager.fileExists(atPath: targetDir.path) {
            try fileManager.createDirectory(at: targetDir, withIntermediateDirectories: true)
        }

        let destinationAppURL = targetDir.appendingPathComponent(stagedAppURL.lastPathComponent, isDirectory: true)

        // 4. Replace existing app safely using a temp backup
        var backupURL: URL?
        if fileManager.fileExists(atPath: destinationAppURL.path) {
            let backup = stagingRoot.appendingPathComponent("old-\(stagedAppURL.lastPathComponent)", isDirectory: true)
            do {
                try fileManager.moveItem(at: destinationAppURL, to: backup)
                backupURL = backup
            } catch {
                throw EmulatorInstallError.installFailed("无法替换旧版本：\(error.localizedDescription)")
            }
        }

        do {
            try fileManager.moveItem(at: stagedAppURL, to: destinationAppURL)
        } catch {
            if let backupURL {
                try? fileManager.moveItem(at: backupURL, to: destinationAppURL)
            }
            throw EmulatorInstallError.installFailed(error.localizedDescription)
        }

        // 5. Clear macOS quarantine attribute best-effort
        _ = try? runCommand(
            executablePath: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", destinationAppURL.path]
        )

        let version = EmulatorUpdateChecker.readBundleVersion(from: destinationAppURL, fileManager: fileManager)
        return EmulatorInstallResult(installedAppURL: destinationAppURL, installedVersion: version)
    }

    private func preferredApplicationsDirectory() -> URL {
        let systemApps = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fileManager.isWritableFile(atPath: systemApps.path) {
            return systemApps
        }
        return fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    private func extractAppBundle(
        from archiveURL: URL,
        preferredNames: [String],
        stagingRoot: URL
    ) throws -> URL {
        let lower = archiveURL.lastPathComponent.lowercased()
        let extractDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)
        try fileManager.createDirectory(at: extractDir, withIntermediateDirectories: true)

        if lower.hasSuffix(".dmg") {
            let plistData = try runCommand(
                executablePath: "/usr/bin/hdiutil",
                arguments: ["attach", archiveURL.path, "-nobrowse", "-readonly", "-plist"]
            )
            guard let mountPoint = Self.parseDMGMountPoint(from: plistData) else {
                throw EmulatorInstallError.extractionFailed("无法解析 DMG 挂载路径")
            }
            defer {
                _ = try? runCommand(
                    executablePath: "/usr/bin/hdiutil",
                    arguments: ["detach", mountPoint, "-force"]
                )
            }

            let mountURL = URL(fileURLWithPath: mountPoint, isDirectory: true)
            guard let foundApp = findAppBundle(in: mountURL, preferredNames: preferredNames) else {
                throw EmulatorInstallError.appBundleNotFoundInArchive
            }

            let stagedCopy = extractDir.appendingPathComponent(foundApp.lastPathComponent, isDirectory: true)
            _ = try runCommand(
                executablePath: "/usr/bin/ditto",
                arguments: [foundApp.path, stagedCopy.path]
            )
            return stagedCopy
        }

        if lower.hasSuffix(".zip") {
            _ = try runCommand(
                executablePath: "/usr/bin/ditto",
                arguments: ["-xk", archiveURL.path, extractDir.path]
            )
            guard let foundApp = findAppBundle(in: extractDir, preferredNames: preferredNames) else {
                throw EmulatorInstallError.appBundleNotFoundInArchive
            }
            return foundApp
        }

        if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
            _ = try runCommand(
                executablePath: "/usr/bin/tar",
                arguments: ["-xf", archiveURL.path, "-C", extractDir.path]
            )
            guard let foundApp = findAppBundle(in: extractDir, preferredNames: preferredNames) else {
                throw EmulatorInstallError.appBundleNotFoundInArchive
            }
            return foundApp
        }

        throw EmulatorInstallError.extractionFailed("不支持的安装包格式：\(archiveURL.lastPathComponent)")
    }

    private func findAppBundle(in directory: URL, preferredNames: [String]) -> URL? {
        let lowerPreferred = Set(preferredNames.map { $0.lowercased() })
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return nil
        }

        var fallback: URL?
        for case let itemURL as URL in enumerator {
            guard itemURL.pathExtension.lowercased() == "app" else { continue }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: itemURL.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            if lowerPreferred.contains(itemURL.lastPathComponent.lowercased()) {
                return itemURL
            }
            if fallback == nil {
                fallback = itemURL
            }
            enumerator.skipDescendants()
        }
        return fallback
    }

    public static func parseDMGMountPoint(from plistData: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            return nil
        }
        for entity in entities {
            if let mountPoint = entity["mount-point"] as? String, !mountPoint.isEmpty {
                return mountPoint
            }
        }
        return nil
    }

    @discardableResult
    private func runCommand(executablePath: String, arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw EmulatorInstallError.extractionFailed("无法执行 \(executablePath)：\(error.localizedDescription)")
        }

        // Drain stdout and stderr concurrently to EOF before waitUntilExit() to avoid 64 KB pipe deadlocks.
        var errData = Data()
        let stderrGroup = DispatchGroup()
        stderrGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            stderrGroup.leave()
        }

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        stderrGroup.wait()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw EmulatorInstallError.extractionFailed(
                errText.isEmpty ? "命令退出码 \(process.terminationStatus)" : errText
            )
        }
        return outData
    }
}
