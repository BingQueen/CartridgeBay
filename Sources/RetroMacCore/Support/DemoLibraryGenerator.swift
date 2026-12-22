import Foundation

/// Generates an original homebrew-style in-memory demo library so users can preview the UI
/// before configuring local ROM folders (contains zero copyrighted first-party game assets).
public enum DemoLibraryGenerator {
    public struct DemoData: Sendable {
        public let systems: [GameSystem]
        public let games: [GameEntry]
    }

    public static func makeDemoLibrary(baseURL: URL = URL(fileURLWithPath: "/tmp/RetroMacDemo")) -> DemoData {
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
                name: "Starlight Drift",
                description: "A fast-paced 16-bit orbital racer built by the homebrew community, featuring Mode 7 horizon bends and chiptune synth tracks.",
                rating: 0.9,
                releaseDate: year(2023),
                developer: "Kestrel Homebrew",
                publisher: "Open Arcade Collective",
                genre: "Racing",
                players: "1-2",
                isFavorite: true,
                playCount: 14,
                lastPlayed: daysAgo(1),
                gameTimeMinutes: 195
            ),
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Amber Citadel.sfc"),
                relativePath: "Amber Citadel.sfc",
                name: "Amber Citadel",
                description: "Explore sun-bleached clockwork towers in this precision platformer inspired by classic 16-bit action adventures.",
                rating: 0.85,
                releaseDate: year(2022),
                developer: "Northwind Studio",
                publisher: "Self-Published",
                genre: "Platformer",
                players: "1",
                isFavorite: true,
                playCount: 9,
                lastPlayed: daysAgo(4),
                gameTimeMinutes: 120
            ),
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Kuroi Signal.sfc"),
                relativePath: "Kuroi Signal.sfc",
                name: "Kuroi Signal",
                description: "A moody side-scrolling shoot-'em-up with branching asteroid sectors and crisp pixel parallax.",
                rating: 0.8,
                releaseDate: year(2021),
                developer: "Pixel Lantern",
                publisher: "Homebrew Press",
                genre: "Shoot 'Em Up",
                players: "1",
                isFavorite: false,
                playCount: 4,
                lastPlayed: daysAgo(12),
                gameTimeMinutes: 48
            ),
            GameEntry(
                systemName: "snes",
                romURL: snes.romDirectory.appendingPathComponent("Harbor Tactics.sfc"),
                relativePath: "Harbor Tactics.sfc",
                name: "Harbor Tactics",
                description: "Compact turn-based maritime strategy where every fog bank and lighthouse shift matters.",
                rating: 0.78,
                releaseDate: year(2024),
                developer: "Pier Nine",
                publisher: "Open Arcade Collective",
                genre: "Strategy",
                players: "1-2",
                isFavorite: false,
                playCount: 2,
                lastPlayed: daysAgo(20),
                gameTimeMinutes: 65
            ),
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Pocket Orchard.gba"),
                relativePath: "Pocket Orchard.gba",
                name: "Pocket Orchard",
                description: "Restore a sleepy hillside terrace with seasonal crops, lantern festivals, and relaxing acoustic melodies.",
                rating: 0.92,
                releaseDate: year(2024),
                developer: "Moss & Bell",
                publisher: "Indie Carts",
                genre: "Simulation",
                players: "1",
                isFavorite: true,
                playCount: 22,
                lastPlayed: daysAgo(2),
                gameTimeMinutes: 310
            ),
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Signal Runner.gba"),
                relativePath: "Signal Runner.gba",
                name: "Signal Runner",
                description: "Courier across neon rooftops while chaining wall-jumps before the radio tower blackout hits.",
                rating: 0.88,
                releaseDate: year(2023),
                developer: "Vector Mint",
                publisher: "Self-Published",
                genre: "Action",
                players: "1",
                isFavorite: false,
                playCount: 11,
                lastPlayed: daysAgo(5),
                gameTimeMinutes: 88
            ),
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Glass Compass.gba"),
                relativePath: "Glass Compass.gba",
                name: "Glass Compass",
                description: "An overhead puzzle adventure centered on rotating mirror ruins and tidal water levels.",
                rating: 0.82,
                releaseDate: year(2022),
                developer: "Sora Works",
                publisher: "Indie Carts",
                genre: "Puzzle",
                players: "1",
                isFavorite: false,
                playCount: 6,
                lastPlayed: daysAgo(9),
                gameTimeMinutes: 74
            ),
            GameEntry(
                systemName: "gba",
                romURL: gba.romDirectory.appendingPathComponent("Metro Drift Zero.gba"),
                relativePath: "Metro Drift Zero.gba",
                name: "Metro Drift Zero",
                description: "Subterranean kart circuits running at a silky 60fps with unlockable boost chassis.",
                rating: 0.76,
                releaseDate: year(2021),
                developer: "Trackline Lab",
                publisher: "Homebrew Press",
                genre: "Racing",
                players: "1",
                isFavorite: false,
                playCount: 3,
                lastPlayed: daysAgo(28),
                gameTimeMinutes: 32
            ),
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Solstice Courier.chd"),
                relativePath: "Solstice Courier.chd",
                name: "Solstice Courier",
                description: "Low-poly alpine delivery adventure featuring crisp dusk lighting and atmospheric ambient radio.",
                rating: 0.94,
                releaseDate: year(2024),
                developer: "Timberline Poly",
                publisher: "DiscForge",
                genre: "Adventure",
                players: "1",
                isFavorite: true,
                playCount: 16,
                lastPlayed: daysAgo(0),
                gameTimeMinutes: 245
            ),
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Echo Station 9.chd"),
                relativePath: "Echo Station 9.chd",
                name: "Echo Station 9",
                description: "Fixed-camera sci-fi mystery set aboard a derelict weather relay orbiting a frozen moon.",
                rating: 0.87,
                releaseDate: year(2023),
                developer: "Redline Studio",
                publisher: "DiscForge",
                genre: "Mystery",
                players: "1",
                isFavorite: false,
                playCount: 7,
                lastPlayed: daysAgo(6),
                gameTimeMinutes: 138
            ),
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Brass Horizon.chd"),
                relativePath: "Brass Horizon.chd",
                name: "Brass Horizon",
                description: "Airship dogfights across canyon archipelagos rendered in nostalgic dithered 3D.",
                rating: 0.84,
                releaseDate: year(2022),
                developer: "Copperwing",
                publisher: "Open Arcade Collective",
                genre: "Flight Action",
                players: "1-2",
                isFavorite: false,
                playCount: 5,
                lastPlayed: daysAgo(15),
                gameTimeMinutes: 91
            ),
            GameEntry(
                systemName: "psx",
                romURL: psx.romDirectory.appendingPathComponent("Nightline Rally.chd"),
                relativePath: "Nightline Rally.chd",
                name: "Nightline Rally",
                description: "Rain-soaked midnight rally stages with arcade drift physics and split-screen ghost trials.",
                rating: 0.81,
                releaseDate: year(2021),
                developer: "Trackline Lab",
                publisher: "DiscForge",
                genre: "Racing",
                players: "1-2",
                isFavorite: false,
                playCount: 0,
                lastPlayed: nil,
                gameTimeMinutes: 0
            )
        ]

        return DemoData(systems: [snes, gba, psx], games: games)
    }
}
