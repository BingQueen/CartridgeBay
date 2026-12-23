import Foundation

/// Parses and merges ES-DE's `es_find_rules.xml` files (bundled + custom overrides).
public enum ESFindRulesParser {
    /// Loads bundled `es_find_rules.xml` and merges `custom_systems/es_find_rules.xml` on top.
    /// Falls back to standard macOS paths when ES-DE.app is not yet installed.
    public static func loadRules(paths: ESDEPaths) -> FindRuleSet {
        var merged = builtInFallbackRules()
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: paths.bundledFindRulesXMLURL.path),
           let bundled = try? parse(fileURL: paths.bundledFindRulesXMLURL) {
            merged = merged.merging(override: bundled)
        }

        if fileManager.fileExists(atPath: paths.customFindRulesXMLURL.path),
           let custom = try? parse(fileURL: paths.customFindRulesXMLURL) {
            merged = merged.merging(override: custom)
        }

        return merged
    }

    public static func parse(fileURL: URL) throws -> FindRuleSet {
        let data = try Data(contentsOf: fileURL)
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> FindRuleSet {
        let document = try XMLDocument(data: data, options: [])
        guard let root = document.rootElement() else {
            return FindRuleSet()
        }

        var emulators: [String: [FindRuleGroup]] = [:]
        var cores: [String: [FindRuleGroup]] = [:]

        for emulatorEl in root.elements(forName: "emulator") {
            guard let name = emulatorEl.attribute(forName: "name")?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                continue
            }
            emulators[name.uppercased()] = parseRuleGroups(from: emulatorEl)
        }

        for coreEl in root.elements(forName: "core") {
            guard let name = coreEl.attribute(forName: "name")?.stringValue?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else {
                continue
            }
            cores[name.uppercased()] = parseRuleGroups(from: coreEl)
        }

        return FindRuleSet(emulators: emulators, cores: cores)
    }

    private static func parseRuleGroups(from element: XMLElement) -> [FindRuleGroup] {
        element.elements(forName: "rule").compactMap { ruleEl in
            let typeRaw = ruleEl.attribute(forName: "type")?.stringValue ?? ""
            let entries = ruleEl.elements(forName: "entry").compactMap { entryEl -> String? in
                let value = (entryEl.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
            guard !entries.isEmpty else { return nil }
            return FindRuleGroup(type: FindRuleType(xmlValue: typeRaw), entries: entries)
        }
    }

    /// Standard macOS install locations used as fallback when ES-DE.app isn't present.
    public static func builtInFallbackRules() -> FindRuleSet {
        FindRuleSet(
            emulators: [
                "RETROARCH": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/RetroArch.app",
                        "~/Applications/RetroArch.app"
                    ]),
                    FindRuleGroup(type: .systempath, entries: ["retroarch"])
                ],
                "DOLPHIN": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Dolphin.app",
                        "~/Applications/Dolphin.app"
                    ]),
                    FindRuleGroup(type: .systempath, entries: ["dolphin-emu"])
                ],
                "PCSX2": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/PCSX2.app",
                        "/Applications/PCSX2-Qt.app",
                        "~/Applications/PCSX2.app"
                    ])
                ],
                "PPSSPP": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/PPSSPPSDL.app",
                        "/Applications/PPSSPP.app",
                        "~/Applications/PPSSPPSDL.app"
                    ]),
                    FindRuleGroup(type: .systempath, entries: ["PPSSPPSDL", "ppsspp"])
                ],
                "DUCKSTATION": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/DuckStation.app",
                        "~/Applications/DuckStation.app"
                    ])
                ],
                "SNES9X": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Snes9x.app",
                        "~/Applications/Snes9x.app"
                    ])
                ],
                "RPCS3": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/RPCS3.app",
                        "~/Applications/RPCS3.app"
                    ])
                ],
                "CEMU": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Cemu.app",
                        "~/Applications/Cemu.app"
                    ])
                ],
                "AZAHAR": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Azahar.app",
                        "~/Applications/Azahar.app"
                    ])
                ],
                "MELONDS": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/melonDS.app",
                        "~/Applications/melonDS.app"
                    ])
                ],
                "MGBA": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/mGBA.app",
                        "~/Applications/mGBA.app"
                    ])
                ],
                "FLYCAST": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Flycast.app",
                        "~/Applications/Flycast.app"
                    ])
                ],
                "XEMU": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/xemu.app",
                        "~/Applications/xemu.app"
                    ])
                ],
                "ARES": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/ares.app",
                        "~/Applications/ares.app"
                    ])
                ],
                "VITA3K": [
                    FindRuleGroup(type: .staticpath, entries: [
                        "/Applications/Vita3K.app",
                        "~/Applications/Vita3K.app"
                    ])
                ]
            ],
            cores: [
                "RETROARCH": [
                    FindRuleGroup(type: .corepath, entries: [
                        "~/Library/Application Support/RetroArch/cores",
                        "/Applications/RetroArch.app/Contents/Resources/cores",
                        "~/Applications/RetroArch.app/Contents/Resources/cores"
                    ])
                ]
            ]
        )
    }
}
