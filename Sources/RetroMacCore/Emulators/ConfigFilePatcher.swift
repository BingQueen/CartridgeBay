import Foundation

/// Lossless line-preserving patcher for RetroArch's `retroarch.cfg` (`key = "value"`).
public enum RetroArchConfigPatcher {
    public static func patch(content: String, updates: [(key: String, value: String)]) -> String {
        guard !updates.isEmpty else { return content }

        let newline = content.contains("\r\n") ? "\r\n" : "\n"
        var lines = content.isEmpty ? [] : content.components(separatedBy: .newlines)
        // Drop single trailing empty line so we don't accumulate extra blank lines
        if lines.last == "" {
            lines.removeLast()
        }

        var remaining: [String: String] = [:]
        var orderedKeys: [String] = []
        for (key, value) in updates {
            if remaining[key] == nil {
                orderedKeys.append(key)
            }
            remaining[key] = value
        }

        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eqIndex].trimmingCharacters(in: .whitespaces)
            if let newValue = remaining.removeValue(forKey: key) {
                lines[index] = "\(key) = \"\(escape(newValue))\""
            }
        }

        for key in orderedKeys {
            if let value = remaining[key] {
                lines.append("\(key) = \"\(escape(value))\"")
            }
        }

        return lines.joined(separator: newline) + newline
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\\\"")
    }
}

/// Lossless section-preserving patcher for INI files used by Dolphin, PCSX2, DuckStation, and PPSSPP.
public enum INIConfigPatcher {
    public struct SectionUpdate: Sendable, Equatable {
        public let section: String
        public let key: String
        public let value: String

        public init(section: String, key: String, value: String) {
            self.section = section
            self.key = key
            self.value = value
        }
    }

    public static func patch(content: String, updates: [SectionUpdate]) -> String {
        guard !updates.isEmpty else { return content }

        let newline = content.contains("\r\n") ? "\r\n" : "\n"
        var lines = content.isEmpty ? [] : content.components(separatedBy: .newlines)
        if lines.last == "" {
            lines.removeLast()
        }

        // Group updates by section preserving order
        var sectionOrder: [String] = []
        var grouped: [String: [String: String]] = [:]
        var keyOrderBySection: [String: [String]] = [:]

        for update in updates {
            if grouped[update.section] == nil {
                sectionOrder.append(update.section)
                grouped[update.section] = [:]
                keyOrderBySection[update.section] = []
            }
            if grouped[update.section]?[update.key] == nil {
                keyOrderBySection[update.section]?.append(update.key)
            }
            grouped[update.section]?[update.key] = update.value
        }

        var output: [String] = []
        var currentSection: String?

        func flushPending(for section: String?) {
            guard let section, let remaining = grouped[section], !remaining.isEmpty else {
                return
            }
            let keys = (keyOrderBySection[section] ?? []).filter { remaining[$0] != nil }
            for key in keys {
                if let value = remaining[key] {
                    output.append("\(key) = \(value)")
                }
            }
            grouped[section] = [:]
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") && trimmed.count >= 3 {
                flushPending(for: currentSection)
                let nameStart = trimmed.index(after: trimmed.startIndex)
                let nameEnd = trimmed.index(before: trimmed.endIndex)
                currentSection = String(trimmed[nameStart..<nameEnd]).trimmingCharacters(in: .whitespaces)
                output.append(line)
                continue
            }

            if let section = currentSection,
               !trimmed.isEmpty,
               !trimmed.hasPrefix("#"),
               !trimmed.hasPrefix(";"),
               let eqIndex = trimmed.firstIndex(of: "=") {
                let key = trimmed[..<eqIndex].trimmingCharacters(in: .whitespaces)
                if let newValue = grouped[section]?.removeValue(forKey: key) {
                    output.append("\(key) = \(newValue)")
                    continue
                }
            }

            output.append(line)
        }

        flushPending(for: currentSection)

        // Append brand-new sections that didn't exist in the original file
        for section in sectionOrder {
            guard let remaining = grouped[section], !remaining.isEmpty else { continue }
            if !output.isEmpty && !(output.last?.isEmpty ?? true) {
                output.append("")
            }
            output.append("[\(section)]")
            let keys = (keyOrderBySection[section] ?? []).filter { remaining[$0] != nil }
            for key in keys {
                if let value = remaining[key] {
                    output.append("\(key) = \(value)")
                }
            }
        }

        return output.joined(separator: newline) + newline
    }
}
