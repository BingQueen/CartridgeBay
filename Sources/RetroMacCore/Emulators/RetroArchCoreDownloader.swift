import Foundation

public enum RetroArchCoreDownloadError: Error, LocalizedError, Equatable {
    case invalidCoreName(String)
    case downloadFailed(String)
    case extractionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCoreName(let name):
            return RetroMacL10n.fmt("error.core.invalidName", "无效的 RetroArch 核心文件名：%@", name)
        case .downloadFailed(let reason):
            return RetroMacL10n.fmt("error.core.downloadFailed", "RetroArch 核心下载失败：%@", reason)
        case .extractionFailed(let reason):
            return RetroMacL10n.fmt("error.core.extractFailed", "RetroArch 核心解压失败：%@", reason)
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
            .appendingPathComponent("retromac-core-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }

        let downloadedURL: URL
        let response: URLResponse
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 180
            request.setValue("RetroMac", forHTTPHeaderField: "User-Agent")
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
