import AppKit
import Foundation

/// Thread-safe in-memory cache for cover and screenshot images loaded off the main thread.
final class CoverImageCache: @unchecked Sendable {
    static let shared = CoverImageCache()

    private let cache = NSCache<NSURL, NSImage>()

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 128 * 1024 * 1024
    }

    func cachedImage(for url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func loadImage(from url: URL) async -> NSImage? {
        let key = url as NSURL
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let loaded: NSImage? = await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url),
                  let image = NSImage(data: data) else {
                return nil
            }
            return image
        }.value

        if let loaded {
            let estimatedCost = Int(loaded.size.width * loaded.size.height * 4)
            cache.setObject(loaded, forKey: key, cost: max(1, estimatedCost))
        }
        return loaded
    }

    func remove(for url: URL) {
        cache.removeObject(forKey: url as NSURL)
    }

    func clear() {
        cache.removeAllObjects()
    }
}
