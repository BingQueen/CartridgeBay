import Foundation

/// Parses ES-DE's rootless `es_settings.xml` file safely using `XMLDocument`.
public enum ESDESettingsParser {
    public static func parse(fileURL: URL) throws -> ESDESettings {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return ESDESettings()
        }
        let data = try Data(contentsOf: fileURL)
        guard let content = String(data: data, encoding: .utf8) else {
            return ESDESettings()
        }
        return try parse(xmlString: content)
    }

    public static func parse(xmlString: String) throws -> ESDESettings {
        // ES-DE's es_settings.xml omits a single root wrapper around its <string>/<bool>/<int> entries.
        let withoutDeclaration = stripXMLDeclaration(from: xmlString)
        let wrapped = "<es_settings_root>\n\(withoutDeclaration)\n</es_settings_root>"
        guard let wrappedData = wrapped.data(using: .utf8) else {
            return ESDESettings()
        }

        let document = try XMLDocument(data: wrappedData, options: [])
        guard let root = document.rootElement() else {
            return ESDESettings()
        }

        var settings = ESDESettings()
        for child in root.children ?? [] {
            guard let element = child as? XMLElement else { continue }
            guard element.name == "string" else { continue }
            guard let name = element.attribute(forName: "name")?.stringValue else { continue }
            let value = element.attribute(forName: "value")?.stringValue ?? ""

            switch name {
            case "ROMDirectory":
                settings.romDirectoryRaw = value.isEmpty ? nil : value
            case "MediaDirectory":
                settings.mediaDirectoryRaw = value.isEmpty ? nil : value
            case "ApplicationLanguage":
                settings.applicationLanguageRaw = value.isEmpty ? nil : value
            default:
                if name.hasPrefix("AlternativeEmulator_") {
                    let systemName = String(name.dropFirst("AlternativeEmulator_".count))
                    if !systemName.isEmpty, !value.isEmpty {
                        settings.alternativeEmulators[systemName] = value
                    }
                }
            }
        }
        return settings
    }

    /// Updates or inserts `<string name="..." value="..." />` in ES-DE's rootless `es_settings.xml`.
    public static func upsertStringSetting(
        name: String,
        value: String,
        at fileURL: URL,
        fileManager: FileManager = .default
    ) throws {
        let existing: String
        if fileManager.fileExists(atPath: fileURL.path) {
            existing = try String(contentsOf: fileURL, encoding: .utf8)
        } else {
            existing = ""
        }

        let updated = upsertingStringSetting(in: existing, name: name, value: value)
        let parent = fileURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: parent.path) {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try Data(updated.utf8).write(to: fileURL, options: .atomic)
    }

    /// Pure-string helper that updates or appends a `<string>` setting while preserving comments and formatting.
    public static func upsertingStringSetting(
        in xmlString: String,
        name: String,
        value: String
    ) -> String {
        let escapedValue = escapeXMLAttribute(value)
        let newLine = "<string name=\"\(name)\" value=\"\(escapedValue)\" />"

        let trimmed = xmlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "<?xml version=\"1.0\"?>\n\(newLine)\n"
        }

        let escapedName = NSRegularExpression.escapedPattern(for: name)
        let pattern = #"<string\s+name\s*=\s*["']\#(escapedName)["']\s+value\s*=\s*["'][^"']*["']\s*/>"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
            let fullRange = NSRange(xmlString.startIndex..<xmlString.endIndex, in: xmlString)
            if regex.firstMatch(in: xmlString, options: [], range: fullRange) != nil {
                return regex.stringByReplacingMatches(
                    in: xmlString,
                    options: [],
                    range: fullRange,
                    withTemplate: NSRegularExpression.escapedTemplate(for: newLine)
                )
            }
        }

        if xmlString.hasSuffix("\n") {
            return "\(xmlString)\(newLine)\n"
        }
        return "\(xmlString)\n\(newLine)\n"
    }

    private static func escapeXMLAttribute(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func stripXMLDeclaration(from string: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<\?xml[^>]*\?>"#, options: [.caseInsensitive]) else {
            return string
        }
        let range = NSRange(string.startIndex..<string.endIndex, in: string)
        return regex.stringByReplacingMatches(in: string, options: [], range: range, withTemplate: "")
    }
}
