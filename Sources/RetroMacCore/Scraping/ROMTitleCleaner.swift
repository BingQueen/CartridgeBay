import CryptoKit
import Foundation

/// Normalizes ROM filenames into clean game titles suitable for metadata search APIs.
public enum ROMTitleCleaner {
    public static func cleanTitle(from fileNameOrTitle: String) -> String {
        var value = (fileNameOrTitle as NSString).deletingPathExtension
        // If there was no real extension (or the title contains dots like "Mr. Driller"), keep original when deleting extension strips meaningful text.
        let originalExt = URL(fileURLWithPath: fileNameOrTitle).pathExtension.lowercased()
        if originalExt.count > 5 || originalExt.contains(" ") {
            value = fileNameOrTitle
        }

        // Remove parenthesized region/revision/disc tags: (USA), (Rev 1), (En,Fr,De), (Disc 1)
        if let parenRegex = try? NSRegularExpression(pattern: #"\([^)]*\)"#) {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            value = parenRegex.stringByReplacingMatches(in: value, range: range, withTemplate: " ")
        }
        // Remove bracketed dump flags: [!], [b1], [h1]
        if let bracketRegex = try? NSRegularExpression(pattern: #"\[[^\]]*\]"#) {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            value = bracketRegex.stringByReplacingMatches(in: value, range: range, withTemplate: " ")
        }

        value = value.replacingOccurrences(of: "_", with: " ")
        value = value.replacingOccurrences(of: "  ", with: " ")

        let components = value.split(whereSeparator: { $0.isWhitespace })
        return components.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lowercased alphanumeric-only key for fuzzy title similarity scoring.
    public static func matchKey(_ text: String) -> String {
        let lower = text.lowercased()
        return String(lower.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}

/// Optional CRC32/MD5/SHA1 file hashes used by ScreenScraper for exact ROM identification.
public struct ROMHashes: Sendable, Equatable {
    public let fileSize: Int64
    public let crc32: String?
    public let md5: String?
    public let sha1: String?

    public init(fileSize: Int64, crc32: String? = nil, md5: String? = nil, sha1: String? = nil) {
        self.fileSize = fileSize
        self.crc32 = crc32
        self.md5 = md5
        self.sha1 = sha1
    }

    public static let defaultMaxHashBytes: Int64 = 64 * 1024 * 1024

    public static func compute(
        for fileURL: URL,
        maxBytes: Int64 = defaultMaxHashBytes,
        fileManager: FileManager = .default
    ) -> ROMHashes? {
        guard let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
              let sizeNumber = attrs[.size] as? NSNumber else {
            return nil
        }
        let fileSize = sizeNumber.int64Value
        guard fileSize > 0, fileSize <= maxBytes,
              let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else {
            return ROMHashes(fileSize: fileSize)
        }

        let crc = computeCRC32Hex(data)
        // Non-cryptographic ROM checksums required by the ScreenScraper v2 lookup API (not used for security).
        let md5Hex = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() // NOSONAR
        let sha1Hex = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined() // NOSONAR
        return ROMHashes(fileSize: fileSize, crc32: crc, md5: md5Hex, sha1: sha1Hex)
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    public static func computeCRC32Hex(_ data: Data) -> String {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let tableIndex = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[tableIndex] ^ (crc >> 8)
        }
        return String(format: "%08x", crc ^ 0xFFFFFFFF)
    }
}
