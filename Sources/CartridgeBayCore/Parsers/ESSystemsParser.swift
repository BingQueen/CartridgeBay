import Foundation

/// Parses and merges ES-DE's `es_systems.xml` files (bundled + custom overrides).
public enum ESSystemsParser {
    /// Loads bundled `es_systems.xml` and merges `custom_systems/es_systems.xml` on top.
    /// Falls back to a curated built-in macOS system list when neither file exists.
    public static func loadSystems(paths: ESDEPaths) -> [GameSystem] {
        var systemsByName: [String: GameSystem] = [:]
        var orderedNames: [String] = []

        func merge(_ systems: [GameSystem]) {
            for system in systems {
                if systemsByName[system.name] == nil {
                    orderedNames.append(system.name)
                }
                systemsByName[system.name] = system
            }
        }

        let fileManager = FileManager.default
        var loadedAny = false

        if fileManager.fileExists(atPath: paths.bundledSystemsXMLURL.path),
           let bundled = try? parse(fileURL: paths.bundledSystemsXMLURL, romsDirectory: paths.romsDirectory) {
            merge(bundled)
            loadedAny = true
        }

        if fileManager.fileExists(atPath: paths.customSystemsXMLURL.path),
           let custom = try? parse(fileURL: paths.customSystemsXMLURL, romsDirectory: paths.romsDirectory) {
            merge(custom)
            loadedAny = true
        }

        if !loadedAny {
            return builtInFallbackSystems(romsDirectory: paths.romsDirectory)
        }

        return orderedNames.compactMap { systemsByName[$0] }
    }

    public static func parse(fileURL: URL, romsDirectory: URL) throws -> [GameSystem] {
        let data = try Data(contentsOf: fileURL)
        return try parse(data: data, romsDirectory: romsDirectory)
    }

    public static func parse(data: Data, romsDirectory: URL) throws -> [GameSystem] {
        let document = try XMLDocument(data: data, options: [])
        guard let root = document.rootElement() else {
            return []
        }

        let systemElements = root.elements(forName: "system")
        var result: [GameSystem] = []
        result.reserveCapacity(systemElements.count)

        for element in systemElements {
            guard let name = trimmedValue(element, tag: "name"), !name.isEmpty else {
                continue
            }
            let fullName = trimmedValue(element, tag: "fullname") ?? name.uppercased()
            let rawPath = trimmedValue(element, tag: "path") ?? "%ROMPATH%/\(name)"
            let resolvedROMDir = resolveROMPath(rawPath, romsDirectory: romsDirectory)

            let extRaw = trimmedValue(element, tag: "extension") ?? ""
            let extensions = Set(
                extRaw
                    .split(whereSeparator: { $0.isWhitespace })
                    .map { $0.lowercased() }
                    .filter { !$0.isEmpty }
            )

            var commands: [EmulatorCommand] = []
            for commandEl in element.elements(forName: "command") {
                let template = (commandEl.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !template.isEmpty else { continue }
                let label = commandEl.attribute(forName: "label")?.stringValue?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let effectiveLabel = label.isEmpty ? "Default" : label
                commands.append(EmulatorCommand(label: effectiveLabel, template: template))
            }

            let platform = trimmedValue(element, tag: "platform") ?? ""
            let theme = trimmedValue(element, tag: "theme") ?? name

            result.append(
                GameSystem(
                    name: name,
                    fullName: fullName,
                    romDirectory: resolvedROMDir,
                    extensions: extensions,
                    commands: commands,
                    platform: platform,
                    theme: theme
                )
            )
        }

        return result
    }

    public static func resolveROMPath(_ rawPath: String, romsDirectory: URL) -> URL {
        let basePath = romsDirectory.path.hasSuffix("/")
            ? String(romsDirectory.path.dropLast())
            : romsDirectory.path
        let replaced = rawPath.replacingOccurrences(of: "%ROMPATH%", with: basePath)
        return ESDEPaths.expandTilde(in: replaced)
    }

    private static func trimmedValue(_ element: XMLElement, tag: String) -> String? {
        guard let raw = element.elements(forName: tag).first?.stringValue else {
            return nil
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Fallback system definitions used when ES-DE.app is not yet installed.
    public static func builtInFallbackSystems(romsDirectory: URL) -> [GameSystem] {
        func make(
            _ name: String,
            _ fullName: String,
            _ extensions: [String],
            _ commands: [(String, String)]
        ) -> GameSystem {
            GameSystem(
                name: name,
                fullName: fullName,
                romDirectory: romsDirectory.appendingPathComponent(name, isDirectory: true),
                extensions: Set(extensions),
                commands: commands.map { EmulatorCommand(label: $0.0, template: $0.1) },
                platform: name,
                theme: name
            )
        }

        return [
            make("nes", "Nintendo Entertainment System", [".nes", ".unf", ".unif", ".zip", ".7z"], [
                ("RetroArch Mesen", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mesen_libretro.dylib %ROM%"),
                ("RetroArch FCEUmm", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/fceumm_libretro.dylib %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("snes", "Super Nintendo", [".sfc", ".smc", ".bs", ".zip", ".7z"], [
                ("RetroArch Snes9x", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/snes9x_libretro.dylib %ROM%"),
                ("Snes9x (Standalone)", "%EMULATOR_SNES9X% %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("gb", "Game Boy", [".gb", ".zip", ".7z"], [
                ("mGBA (Standalone)", "%EMULATOR_MGBA% -f %ROM%"),
                ("RetroArch Gambatte", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/gambatte_libretro.dylib %ROM%")
            ]),
            make("gbc", "Game Boy Color", [".gbc", ".zip", ".7z"], [
                ("mGBA (Standalone)", "%EMULATOR_MGBA% -f %ROM%"),
                ("RetroArch Gambatte", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/gambatte_libretro.dylib %ROM%")
            ]),
            make("gba", "Game Boy Advance", [".gba", ".agb", ".zip", ".7z"], [
                ("RetroArch mGBA", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mgba_libretro.dylib %ROM%"),
                ("mGBA (Standalone)", "%EMULATOR_MGBA% -f %ROM%")
            ]),
            make("nds", "Nintendo DS", [".nds", ".dsi", ".zip", ".7z"], [
                ("melonDS (Standalone)", "%EMULATOR_MELONDS% %ROM%"),
                ("RetroArch melonDS DS", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/melondsds_libretro.dylib %ROM%")
            ]),
            make("3ds", "Nintendo 3DS", [".3ds", ".3dsx", ".cci", ".cxi", ".app", ".zcci"], [
                ("Azahar (Standalone)", "%EMULATOR_AZAHAR% %ROM%")
            ]),
            make("n64", "Nintendo 64", [".n64", ".z64", ".v64", ".zip", ".7z"], [
                ("RetroArch Mupen64Plus-Next", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mupen64plus_next_libretro.dylib %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("gc", "Nintendo GameCube", [".ciso", ".gcm", ".gcz", ".iso", ".rvz", ".m3u", ".wia"], [
                ("Dolphin (Standalone)", "%EMULATOR_DOLPHIN% -b -e %ROM%")
            ]),
            make("wii", "Nintendo Wii", [".ciso", ".gcm", ".gcz", ".iso", ".rvz", ".wbfs", ".m3u", ".wia"], [
                ("Dolphin (Standalone)", "%EMULATOR_DOLPHIN% -b -e %ROM%")
            ]),
            make("wiiu", "Nintendo Wii U", [".wua", ".wud", ".wux", ".rpx"], [
                ("Cemu (Standalone)", "%EMULATOR_CEMU% -f -g %ROM%")
            ]),
            make("psx", "Sony PlayStation", [".bin", ".cue", ".chd", ".pbp", ".iso", ".m3u"], [
                ("DuckStation (Standalone)", "%EMULATOR_DUCKSTATION% -batch -fullscreen -- %ROM%"),
                ("RetroArch SwanStation", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/swanstation_libretro.dylib %ROM%")
            ]),
            make("ps2", "Sony PlayStation 2", [".bin", ".chd", ".cso", ".gz", ".iso", ".m3u"], [
                ("PCSX2 (Standalone)", "%EMULATOR_PCSX2% -batch -fullscreen -- %ROM%")
            ]),
            make("ps3", "Sony PlayStation 3", [".ps3", ".ps3dir", ".desktop", ".m3u"], [
                ("RPCS3 (Standalone)", "%EMULATOR_RPCS3% --no-gui %ROM%")
            ]),
            make("psp", "Sony PlayStation Portable", [".cso", ".chd", ".iso", ".pbp", ".elf"], [
                ("PPSSPP (Standalone)", "%EMULATOR_PPSSPP% --fullscreen %ROM%"),
                ("RetroArch PPSSPP", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/ppsspp_libretro.dylib %ROM%")
            ]),
            make("psvita", "Sony PlayStation Vita", [".psvita", ".vpk", ".zip"], [
                ("Vita3K (Standalone)", "%EMULATOR_VITA3K% --fullscreen -r %ROM%")
            ]),
            make("megadrive", "Sega Mega Drive / Genesis", [".md", ".gen", ".smd", ".bin", ".zip", ".7z"], [
                ("RetroArch Genesis Plus GX", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/genesis_plus_gx_libretro.dylib %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("saturn", "Sega Saturn", [".bin", ".cue", ".chd", ".iso", ".m3u", ".mds"], [
                ("RetroArch Beetle Saturn", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mednafen_saturn_libretro.dylib %ROM%"),
                ("RetroArch Kronos", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/kronos_libretro.dylib %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("dreamcast", "Sega Dreamcast", [".cdi", ".chd", ".cue", ".gdi", ".m3u"], [
                ("RetroArch Flycast", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/flycast_libretro.dylib %ROM%"),
                ("Flycast (Standalone)", "%EMULATOR_FLYCAST% %ROM%")
            ]),
            make("pcengine", "NEC PC Engine / TurboGrafx-16", [".pce", ".ccd", ".chd", ".cue", ".zip", ".7z"], [
                ("RetroArch Beetle PCE", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mednafen_pce_libretro.dylib %ROM%"),
                ("RetroArch Beetle PCE Fast", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mednafen_pce_fast_libretro.dylib %ROM%"),
                ("ares (Standalone)", "%EMULATOR_ARES% --fullscreen %ROM%")
            ]),
            make("xbox", "Microsoft Xbox", [".iso", ".xiso"], [
                ("xemu (Standalone)", "%EMULATOR_XEMU% -full-screen -dvd_path %ROM%")
            ]),
            make("arcade", "Arcade", [".zip", ".7z", ".chd"], [
                ("RetroArch FinalBurn Neo", "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/fbneo_libretro.dylib %ROM%")
            ])
        ]
    }
}
