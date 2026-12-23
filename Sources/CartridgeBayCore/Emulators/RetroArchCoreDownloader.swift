import Foundation

public enum RetroArchCoreDownloadError: Error, LocalizedError, Equatable {
    case invalidCoreName(String)
    case downloadFailed(String)
    case extractionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCoreName(let name):
            return CartridgeBayL10n.fmt("error.core.invalidName", "无效的 RetroArch 核心文件名：%@", name)
        case .downloadFailed(let reason):
            return CartridgeBayL10n.fmt("error.core.downloadFailed", "RetroArch 核心下载失败：%@", reason)
        case .extractionFailed(let reason):
            return CartridgeBayL10n.fmt("error.core.extractFailed", "RetroArch 核心解压失败：%@", reason)
        }
    }
}

/// Downloads official libretro cores (`<name>_libretro.dylib`) from the libretro buildbot —
/// the same source RetroArch's built-in "Core Downloader" uses — into the user's cores directory.
public struct RetroArchCoreDownloader: Sendable {
    public static let buildbotBaseURL = URL(string: "https://buildbot.libretro.com/nightly/apple/osx")!

    private let tools: InstallerToolPaths

    public init(tools: InstallerToolPaths = InstallerToolPaths()) {
        self.tools = tools
    }

    /// Architecture folder on the buildbot matching the running host (RetroArch Universal runs natively).
    public static var hostArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// Accepts only plain libretro core filenames such as `snes9x_libretro.dylib`.
    public static func isValidCoreFilename(_ name: String) -> Bool {
        guard name.hasSuffix("_libretro.dylib"), name.count > "_libretro.dylib".count else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.")
        return name.unicodeScalars.allSatisfy { allowed.contains($0) } && !name.contains("..")
    }

    public static func downloadURL(coreFilename: String, architecture: String = hostArchitecture) -> URL? {
        guard isValidCoreFilename(coreFilename) else { return nil }
        return buildbotBaseURL
            .appendingPathComponent(architecture, isDirectory: true)
            .appendingPathComponent("latest", isDirectory: true)
            .appendingPathComponent("\(coreFilename).zip", isDirectory: false)
    }

    /// Downloads and installs `coreFilename` into `directory`, returning the installed `.dylib` URL.
    @discardableResult
    public func download(coreFilename: String, into directory: URL) async throws -> URL {
        guard let url = Self.downloadURL(coreFilename: coreFilename) else {
            throw RetroArchCoreDownloadError.invalidCoreName(coreFilename)
        }

        let fileManager = FileManager.default
        let staging = fileManager.temporaryDirectory
            .appendingPathComponent("cartridgebay-core-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        let downloadedURL: URL
        let response: URLResponse
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 180
            request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")
            (downloadedURL, response) = try await URLSession.shared.download(for: request)
        } catch {
            throw RetroArchCoreDownloadError.downloadFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw RetroArchCoreDownloadError.downloadFailed("HTTP \(http.statusCode) — \(url.absoluteString)")
        }

        let zipURL = staging.appendingPathComponent("\(coreFilename).zip")
        try fileManager.moveItem(at: downloadedURL, to: zipURL)

        let extractDir = staging.appendingPathComponent("extracted", isDirectory: true)
        try fileManager.createDirectory(at: extractDir, withIntermediateDirectories: true)
        try runTool(tools.dittoPath, ["-xk", zipURL.path, extractDir.path])

        guard let extracted = findFile(named: coreFilename, in: extractDir, fileManager: fileManager) else {
            throw RetroArchCoreDownloadError.extractionFailed(coreFilename)
        }

        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let destination = directory.appendingPathComponent(coreFilename, isDirectory: false)
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: extracted, to: destination)
        try? runTool(tools.xattrPath, ["-d", "com.apple.quarantine", destination.path])
        return destination
    }

    public enum AssetBundle: String, CaseIterable, Sendable {
        case assets
        case autoconfig
        case info

        public var downloadURL: URL {
            switch self {
            case .assets:
                return URL(string: "https://buildbot.libretro.com/assets/frontend/assets.zip")!
            case .autoconfig:
                return URL(string: "https://buildbot.libretro.com/assets/frontend/autoconfig.zip")!
            case .info:
                return URL(string: "https://buildbot.libretro.com/assets/frontend/info.zip")!
            }
        }

        public func destinationDirectory(homeDirectory: URL) -> URL {
            let base = homeDirectory.appendingPathComponent("Library/Application Support/RetroArch", isDirectory: true)
            switch self {
            case .assets:
                return base.appendingPathComponent("assets", isDirectory: true)
            case .autoconfig:
                return base.appendingPathComponent("autoconfig", isDirectory: true)
            case .info:
                return base.appendingPathComponent("cores", isDirectory: true)
            }
        }

        public var localizedLabel: String {
            switch self {
            case .assets:
                return CartridgeBayL10n.tr("retroarch.assets.bundleAssets", "菜单素材与中文字体包 (assets.zip)")
            case .autoconfig:
                return CartridgeBayL10n.tr("retroarch.assets.bundleAutoconfig", "手柄自动配置包 (autoconfig.zip)")
            case .info:
                return CartridgeBayL10n.tr("retroarch.assets.bundleInfo", "核心信息文件 (info.zip)")
            }
        }
    }

    public func isAssetsInstalled(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> Bool {
        let assetsDir = AssetBundle.assets.destinationDirectory(homeDirectory: homeDirectory)
        let ozoneDir = assetsDir.appendingPathComponent("ozone", isDirectory: true)
        let xmbDir = assetsDir.appendingPathComponent("xmb", isDirectory: true)
        return fileManager.fileExists(atPath: ozoneDir.path) || fileManager.fileExists(atPath: xmbDir.path)
    }

    /// Downloads and extracts official RetroArch frontend bundles (`assets.zip`, `autoconfig.zip`, `info.zip`)
    /// so CJK fonts, Ozone/XMB icons, and gamepad profiles work out of the box.
    public func downloadAllAssetBundles(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws {
        let fileManager = FileManager.default
        let bundles = AssetBundle.allCases
        for (index, bundle) in bundles.enumerated() {
            if Task.isCancelled { break }
            onProgress?(CartridgeBayL10n.fmt(
                "status.retroarchAssetsDownloading",
                "正在下载 (%d/%d)：%@…",
                index + 1,
                bundles.count,
                bundle.localizedLabel
            ))

            let staging = fileManager.temporaryDirectory
                .appendingPathComponent("cartridgebay-ra-\(bundle.rawValue)-\(UUID().uuidString)", isDirectory: true)
            try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fileManager.removeItem(at: staging) }

            let downloadedURL: URL
            let response: URLResponse
            do {
                var request = URLRequest(url: bundle.downloadURL)
                request.timeoutInterval = 300
                request.setValue("CartridgeBay", forHTTPHeaderField: "User-Agent")
                (downloadedURL, response) = try await URLSession.shared.download(for: request)
            } catch {
                throw RetroArchCoreDownloadError.downloadFailed(error.localizedDescription)
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw RetroArchCoreDownloadError.downloadFailed("HTTP \(http.statusCode) — \(bundle.downloadURL.absoluteString)")
            }

            let zipURL = staging.appendingPathComponent("\(bundle.rawValue).zip")
            try fileManager.moveItem(at: downloadedURL, to: zipURL)

            let destDir = bundle.destinationDirectory(homeDirectory: homeDirectory)
            try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)
            try runTool(tools.dittoPath, ["-xk", zipURL.path, destDir.path])
        }
    }

    private func findFile(named name: String, in directory: URL, fileManager: FileManager) -> URL? {
        let direct = directory.appendingPathComponent(name)
        if fileManager.fileExists(atPath: direct.path) {
            return direct
        }
        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        for case let url as URL in enumerator where url.lastPathComponent == name {
            return url
        }
        return nil
    }

    private func runTool(_ path: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            throw RetroArchCoreDownloadError.extractionFailed(error.localizedDescription)
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let message = String(data: errData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw RetroArchCoreDownloadError.extractionFailed(
                message.isEmpty ? "\(path) exit \(process.terminationStatus)" : message
            )
        }
    }
}
