import Foundation

/// Generates an original homebrew-style in-memory demo library so users can preview the UI
/// before configuring local ROM folders (contains zero copyrighted first-party game assets).
public enum DemoLibraryGenerator {
    public struct DemoData: Sendable {
        public let systems: [GameSystem]
        public let games: [GameEntry]
    }

    public static func makeDemoLibrary(
        baseURL: URL = URL(fileURLWithPath: "/tmp/RetroMacDemo") // NOSONAR
    ) -> DemoData {
        let snes = GameSystem(
            name: "snes",
            fullName: "Super Nintendo",
            romDirectory: baseURL.appendingPathComponent("snes", isDirectory: true),
            extensions: [".sfc", ".smc"],
            commands: [
                EmulatorCommand(
                    label: "RetroArch Snes9x",
                    template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/snes9x_libretro.dylib %ROM%"
                )
            ]
        )

        let gba = GameSystem(
            name: "gba",
            fullName: "Game Boy Advance",
            romDirectory: baseURL.appendingPathComponent("gba", isDirectory: true),
            extensions: [".gba"],
            commands: [
                EmulatorCommand(
                    label: "RetroArch mGBA",
                    template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/mgba_libretro.dylib %ROM%"
                )
            ]
        )

        let psx = GameSystem(
            name: "psx",
            fullName: "Sony PlayStation",
            romDirectory: baseURL.appendingPathComponent("psx", isDirectory: true),
            extensions: [".chd", ".cue"],
            commands: [
                EmulatorCommand(
                    label: "DuckStation (Standalone)",
                    template: "%EMULATOR_DUCKSTATION% -batch -fullscreen -- %ROM%"
                ),
                EmulatorCommand(
                    label: "RetroArch SwanStation",
                    template: "%EMULATOR_RETROARCH% -L %CORE_RETROARCH%/swanstation_libretro.dylib %ROM%"
                )
            ]
        )

        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        func daysAgo(_ days: Int) -> Date {
            calendar.date(byAdding: .day, value: -days, to: now) ?? now
        }
        func year(_ value: Int) -> Date {
            calendar.date(from: DateComponents(year: value, month: 6, day: 15)) ?? now
        }

        let games: [GameEntry] = [
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Starlight Drift.sfc"),
                relativePath: "Starlight Drift.sfc",
                name: "Starlight Drift"
            ) { item in
                item.description = "A fast-paced 16-bit orbital racer built by the homebrew community, featuring Mode 7 horizon bends and chiptune synth tracks."
                item.rating = 0.9
                item.releaseDate = year(2023)
                item.developer = "Kestrel Homebrew"
                item.publisher = "Open Arcade Collective"
                item.genre = "Racing"
                item.players = "1-2"
                item.isFavorite = true
                item.playCount = 14
                item.lastPlayed = daysAgo(1)
                item.gameTimeMinutes = 195
            },
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Amber Citadel.sfc"),
                relativePath: "Amber Citadel.sfc",
                name: "Amber Citadel"
            ) { item in
                item.description = "Explore sun-bleached clockwork towers in this precision platformer inspired by classic 16-bit action adventures."
                item.rating = 0.85
                item.releaseDate = year(2022)
                item.developer = "Northwind Studio"
                item.publisher = "Self-Published"
                item.genre = "Platformer"
                item.players = "1"
                item.isFavorite = true
                item.playCount = 9
                item.lastPlayed = daysAgo(4)
                item.gameTimeMinutes = 120
            },
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Kuroi Signal.sfc"),
                relativePath: "Kuroi Signal.sfc",
                name: "Kuroi Signal"
            ) { item in
                item.description = "A moody side-scrolling shoot-'em-up with branching asteroid sectors and crisp pixel parallax."
                item.rating = 0.8
                item.releaseDate = year(2021)
                item.developer = "Pixel Lantern"
                item.publisher = "Homebrew Press"
                item.genre = "Shoot 'Em Up"
                item.players = "1"
                item.playCount = 4
                item.lastPlayed = daysAgo(12)
                item.gameTimeMinutes = 48
            },
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Harbor Tactics.sfc"),
                relativePath: "Harbor Tactics.sfc",
                name: "Harbor Tactics"
            ) { item in
                item.description = "Compact turn-based maritime strategy where every fog bank and lighthouse shift matters."
                item.rating = 0.78
                item.releaseDate = year(2024)
                item.developer = "Pier Nine"
                item.publisher = "Open Arcade Collective"
                item.genre = "Strategy"
                item.players = "1-2"
                item.playCount = 2
                item.lastPlayed = daysAgo(20)
                item.gameTimeMinutes = 65
            },
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Pocket Orchard.gba"),
                relativePath: "Pocket Orchard.gba",
                name: "Pocket Orchard"
            ) { item in
                item.description = "Restore a sleepy hillside terrace with seasonal crops, lantern festivals, and relaxing acoustic melodies."
                item.rating = 0.92
                item.releaseDate = year(2024)
                item.developer = "Moss & Bell"
                item.publisher = "Indie Carts"
                item.genre = "Simulation"
                item.players = "1"
                item.isFavorite = true
                item.playCount = 22
                item.lastPlayed = daysAgo(2)
                item.gameTimeMinutes = 310
            },
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Signal Runner.gba"),
                relativePath: "Signal Runner.gba",
                name: "Signal Runner"
            ) { item in
                item.description = "Courier across neon rooftops while chaining wall-jumps before the radio tower blackout hits."
                item.rating = 0.88
                item.releaseDate = year(2023)
                item.developer = "Vector Mint"
                item.publisher = "Self-Published"
                item.genre = "Action"
                item.players = "1"
                item.playCount = 11
                item.lastPlayed = daysAgo(5)
                item.gameTimeMinutes = 88
            },
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Glass Compass.gba"),
                relativePath: "Glass Compass.gba",
                name: "Glass Compass"
            ) { item in
                item.description = "An overhead puzzle adventure centered on rotating mirror ruins and tidal water levels."
                item.rating = 0.82
                item.releaseDate = year(2022)
                item.developer = "Sora Works"
                item.publisher = "Indie Carts"
                item.genre = "Puzzle"
                item.players = "1"
                item.playCount = 6
                item.lastPlayed = daysAgo(9)
                item.gameTimeMinutes = 74
            },
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Metro Drift Zero.gba"),
                relativePath: "Metro Drift Zero.gba",
                name: "Metro Drift Zero"
            ) { item in
                item.description = "Subterranean kart circuits running at a silky 60fps with unlockable boost chassis."
                item.rating = 0.76
                item.releaseDate = year(2021)
                item.developer = "Trackline Lab"
                item.publisher = "Homebrew Press"
                item.genre = "Racing"
                item.players = "1"
                item.playCount = 3
                item.lastPlayed = daysAgo(28)
                item.gameTimeMinutes = 32
            },
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Solstice Courier.chd"),
                relativePath: "Solstice Courier.chd",
                name: "Solstice Courier"
            ) { item in
                item.description = "Low-poly alpine delivery adventure featuring crisp dusk lighting and atmospheric ambient radio."
                item.rating = 0.94
                item.releaseDate = year(2024)
                item.developer = "Timberline Poly"
                item.publisher = "DiscForge"
                item.genre = "Adventure"
                item.players = "1"
                item.isFavorite = true
                item.playCount = 16
                item.lastPlayed = daysAgo(0)
                item.gameTimeMinutes = 245
            },
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Echo Station 9.chd"),
                relativePath: "Echo Station 9.chd",
                name: "Echo Station 9"
            ) { item in
                item.description = "Fixed-camera sci-fi mystery set aboard a derelict weather relay orbiting a frozen moon."
                item.rating = 0.87
                item.releaseDate = year(2023)
                item.developer = "Redline Studio"
                item.publisher = "DiscForge"
                item.genre = "Mystery"
                item.players = "1"
                item.playCount = 7
                item.lastPlayed = daysAgo(6)
                item.gameTimeMinutes = 138
            },
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Brass Horizon.chd"),
                relativePath: "Brass Horizon.chd",
                name: "Brass Horizon"
            ) { item in
                item.description = "Airship dogfights across canyon archipelagos rendered in nostalgic dithered 3D."
                item.rating = 0.84
                item.releaseDate = year(2022)
                item.developer = "Copperwing"
                item.publisher = "Open Arcade Collective"
                item.genre = "Flight Action"
                item.players = "1-2"
                item.playCount = 5
                item.lastPlayed = daysAgo(15)
                item.gameTimeMinutes = 91
            },
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Nightline Rally.chd"),
                relativePath: "Nightline Rally.chd",
                name: "Nightline Rally"
            ) { item in
                item.description = "Rain-soaked midnight rally stages with arcade drift physics and split-screen ghost trials."
                item.rating = 0.81
                item.releaseDate = year(2021)
                item.developer = "Trackline Lab"
                item.publisher = "DiscForge"
                item.genre = "Racing"
                item.players = "1-2"
            }
        ]

        return DemoData(systems: [snes, gba, psx], games: games)
    }
}
