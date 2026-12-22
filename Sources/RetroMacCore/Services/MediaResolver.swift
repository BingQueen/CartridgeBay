import Foundation

/// Resolves ES-DE `downloaded_media/<system>/` artwork URLs for a game.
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

        func find(in subfolder: String) -> URL? {
            let folderURL = systemMediaDir.appendingPathComponent(subfolder, isDirectory: true)
            for ext in supportedImageExtensions {
                let candidate = folderURL.appendingPathComponent(baseRelativePath + ext, isDirectory: false)
                if fileExists(candidate.path) {
                    return candidate
                }
            }
            return nil
        }

        return GameMedia(
            coverURL: find(in: "covers"),
            box3DURL: find(in: "3dboxes"),
            miximageURL: find(in: "miximages"),
            screenshotURL: find(in: "screenshots"),
            titleScreenURL: find(in: "titlescreens"),
            marqueeURL: find(in: "marquees"),
            fanartURL: find(in: "fanart")
        )
    }

    /// Removes only the final filename extension while keeping relative subdirectories intact.
    public static func stripExtension(from relativePath: String) -> String {
        let nsPath = relativePath as NSString
        return nsPath.deletingPathExtension
    }
}
