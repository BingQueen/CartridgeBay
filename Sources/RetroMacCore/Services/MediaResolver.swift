import Foundation

/// Canonical media subdirectories inside ES-DE's `downloaded_media/<system>/`.
public enum MediaKind: String, Sendable, CaseIterable {
    case covers
    case box3D = "3dboxes"
    case miximages
    case screenshots
    case titlescreens
    case marquees
    case fanart
}

/// Destination descriptor specifying where a media asset should be stored in ES-DE's layout.
public struct MediaSaveTarget: Sendable, Equatable {
    public let mediaDirectory: URL
    public let systemName: String
    public let relativePath: String
    public let kind: MediaKind
    public let fileExtension: String

    public init(
        mediaDirectory: URL,
        systemName: String,
        relativePath: String,
        kind: MediaKind,
        fileExtension: String
    ) {
        self.mediaDirectory = mediaDirectory
        self.systemName = systemName
        self.relativePath = relativePath
        self.kind = kind
        self.fileExtension = fileExtension
    }
}

/// Resolves and persists ES-DE `downloaded_media/<system>/` artwork URLs for a game.
public enum MediaResolver {
    public static let supportedImageExtensions = [".png", ".jpg", ".jpeg", ".webp"]

    public static func resolveMedia(
        mediaDirectory: URL,
        systemName: String,
        relativePath: String,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> GameMedia {
        let systemMediaDir = mediaDirectory.appendingPathComponent(systemName, isDirectory: true)
        let normalizedRelative = GamelistStore.normalizeGamelistPath(relativePath)
        let baseRelativePath = stripExtension(from: normalizedRelative)

        func find(in kind: MediaKind) -> URL? {
            let folderURL = systemMediaDir.appendingPathComponent(kind.rawValue, isDirectory: true)
            for ext in supportedImageExtensions {
                let candidate = folderURL.appendingPathComponent(baseRelativePath + ext, isDirectory: false)
                if fileExists(candidate.path) {
                    return candidate
                }
            }
            return nil
        }

        return GameMedia(
            coverURL: find(in: .covers),
            box3DURL: find(in: .box3D),
            miximageURL: find(in: .miximages),
            screenshotURL: find(in: .screenshots),
            titleScreenURL: find(in: .titlescreens),
            marqueeURL: find(in: .marquees),
            fanartURL: find(in: .fanart)
        )
    }

    /// Returns the canonical ES-DE destination URL for a media asset of the given kind and extension.
    public static func targetMediaURL(for target: MediaSaveTarget) -> URL {
        let normalizedRelative = GamelistStore.normalizeGamelistPath(target.relativePath)
        let baseRelativePath = stripExtension(from: normalizedRelative)
        let cleanExt = normalizeExtension(target.fileExtension)
        return target.mediaDirectory
            .appendingPathComponent(target.systemName, isDirectory: true)
            .appendingPathComponent(target.kind.rawValue, isDirectory: true)
            .appendingPathComponent(baseRelativePath + cleanExt, isDirectory: false)
    }

    /// Saves artwork bytes atomically into the canonical ES-DE media folder.
    /// When `overwrite` is true, removes sibling files with different image extensions
    /// for the same `kind` and game base path so stale artwork never shadows the new image.
    @discardableResult
    public static func saveMediaData(
        _ data: Data,
        to target: MediaSaveTarget,
        overwrite: Bool = true,
        fileManager: FileManager = .default
    ) throws -> URL {
        let destination = targetMediaURL(for: target)

        let normalizedRelative = GamelistStore.normalizeGamelistPath(target.relativePath)
        let baseRelativePath = stripExtension(from: normalizedRelative)
        let kindFolder = target.mediaDirectory
            .appendingPathComponent(target.systemName, isDirectory: true)
            .appendingPathComponent(target.kind.rawValue, isDirectory: true)

        if !overwrite {
            for ext in supportedImageExtensions {
                let existing = kindFolder.appendingPathComponent(baseRelativePath + ext, isDirectory: false)
                if fileManager.fileExists(atPath: existing.path) {
                    return existing
                }
            }
        }

        let parentDir = destination.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parentDir.path) {
            try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        if overwrite {
            for ext in supportedImageExtensions {
                let sibling = kindFolder.appendingPathComponent(baseRelativePath + ext, isDirectory: false)
                if sibling.standardizedFileURL != destination.standardizedFileURL,
                   fileManager.fileExists(atPath: sibling.path) {
                    try? fileManager.removeItem(at: sibling)
                }
            }
        }

        try data.write(to: destination, options: .atomic)
        return destination
    }

    /// Removes only the final filename extension while keeping relative subdirectories intact.
    public static func stripExtension(from relativePath: String) -> String {
        let nsPath = relativePath as NSString
        return nsPath.deletingPathExtension
    }

    private static func normalizeExtension(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let withDot = trimmed.hasPrefix(".") ? trimmed : ".\(trimmed)"
        if supportedImageExtensions.contains(withDot) {
            return withDot
        }
        return ".png"
    }
}
