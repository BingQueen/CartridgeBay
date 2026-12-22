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

    private static func stripXMLDeclaration(from string: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"<\?xml[^>]*\?>"#, options: [.caseInsensitive]) else {
            return string
        }
        let range = NSRange(string.startIndex..<string.endIndex, in: string)
        return regex.stringByReplacingMatches(in: string, options: [], range: range, withTemplate: "")
    }
}
