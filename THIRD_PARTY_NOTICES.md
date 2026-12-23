# Third-Party Notices & Licenses

CartridgeBay itself is an original macOS application built purely on Apple's `SwiftUI` and `Foundation` frameworks with **zero embedded third-party code dependencies**, and is distributed under the [MIT License](LICENSE).

CartridgeBay **does not bundle, host, or redistribute** third-party emulator binaries, game ROMs, BIOS files, firmware, or decryption keys in its official releases. When a user chooses to install an emulator or scrape metadata through CartridgeBay, the application fetches official release packages or metadata directly from upstream sources on the user's behalf.

All product names, logos, and trademarks belong to their respective owners. CartridgeBay is an independent open-source frontend and is not affiliated with, endorsed by, or sponsored by any of the projects or services listed below.

---

## Supported External Frontends & Emulators

| Project | Homepage / Source | Upstream License |
| :--- | :--- | :--- |
| **ES-DE** (EmulationStation Desktop Edition) | https://es-de.org/ | MIT License |
| **RetroArch** | https://www.retroarch.com/ | GPL-3.0 |
| **Dolphin** | https://dolphin-emu.org/ | GPL-2.0-or-later |
| **PCSX2** | https://pcsx2.net/ | GPL-3.0-or-later |
| **DuckStation** | https://www.duckstation.org/ | PolyForm Strict / Non-Commercial (see upstream repo) |
| **PPSSPP** | https://www.ppsspp.org/ | GPL-2.0-or-later |
| **Snes9x** | https://www.snes9x.com/ | Snes9x Non-Commercial License |
| **RPCS3** | https://rpcs3.net/ | GPL-2.0-only |
| **Cemu** | https://cemu.info/ | MPL-2.0 |
| **Azahar** | https://azahar-emu.org/ | GPL-2.0-or-later |
| **melonDS** | https://melonds.kuribo64.net/ | GPL-3.0-or-later |
| **mGBA** | https://mgba.io/ | MPL-2.0 |
| **Flycast** | https://github.com/flyinghead/flycast | GPL-2.0-only |
| **xemu** | https://xemu.app/ | GPL-2.0-only |
| **ares** | https://ares-emu.net/ | ISC License |
| **Vita3K** | https://vita3k.org/ | GPL-2.0-only |

> **Note on optional local bundling (`packaging/bundle-apps.sh`)**: The repository includes a helper script for personal local bundling of `.app` packages into `CartridgeBay.app/Contents/Resources/BundledApps/`. If you create a custom redistributed build containing third-party binaries, you are solely responsible for complying with each project's respective license (including GPL source-code obligations and non-redistribution / non-commercial restrictions).

---

## External APIs & Metadata Services

- **Homebrew Formulae Cask JSON API** (`https://formulae.brew.sh/api/cask/`): Used as a metadata index to resolve official upstream macOS installer URLs and version numbers. Homebrew is licensed under the **BSD-2-Clause License** (https://brew.sh/).
- **GitHub Releases API / Atom Feeds**: Used to check official upstream releases and CartridgeBay updates.
- **IGDB (Twitch)**: Optional user-configured metadata and artwork scraper API (https://www.igdb.com/). Subject to IGDB / Twitch API Terms of Service.
- **ScreenScraper**: Optional user-configured metadata and artwork scraper API (https://www.screenscraper.fr/). Subject to ScreenScraper Terms of Use.
