<div align="center">
  <img src="docs/assets/icon.png" width="112" height="112" alt="CartridgeBay Icon" />
  <h1>CartridgeBay</h1>
  <p><strong>Native macOS retro game library & emulator frontend powered by ES-DE as the single source of truth</strong></p>
  <p>OpenEmu-class desktop polish · RetroBat-style convenience · ES-DE Big Picture mode</p>
  <p>
    <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
  </p>
  <p>
    <a href="https://github.com/BingQueen/CartridgeBay/actions/workflows/macos-ci.yml"><img src="https://github.com/BingQueen/CartridgeBay/actions/workflows/macos-ci.yml/badge.svg" alt="macOS CI" /></a>
    <a href="https://github.com/BingQueen/CartridgeBay/releases"><img src="https://img.shields.io/github/v/release/BingQueen/CartridgeBay?include_prereleases&sort=semver" alt="Latest Release" /></a>
    <img src="https://img.shields.io/badge/macOS-14%2B%20Universal-111111?logo=apple" alt="macOS 14+ Universal" />
    <img src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift 5.9" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  </p>
</div>

---

## Why CartridgeBay?

macOS has long lacked a free, open-source retro game frontend that feels genuinely **native on the desktop**, **effortless to manage**, and **controller-ready on the couch**:

- **Zero emulator-core maintenance**: Delegates emulation and Big Picture theming to RetroArch, standalone emulators, and `ES-DE.app`, avoiding licensing conflicts and solo-maintainer burnout.
- **Single Source of Truth**: Directly reads and writes ES-DE's standard layout (`~/ROMs`, `gamelist.xml`, `downloaded_media`, `es_systems.xml`, `es_find_rules.xml`) instead of inventing a duplicate database.
- **Pure native stack**: Built with Swift 5.9, SwiftUI, and `Foundation` — zero third-party dependencies, distributed as a non-sandboxed Universal (`arm64` + `x86_64`) app.

---

## Architecture

```mermaid
flowchart LR
  User["Keyboard / Controller"] --> Desktop["Desktop UI (Native SwiftUI)"]
  Desktop -->|"⌘⇧B Toggle & Hide"| ESDE["Big Picture (ES-DE.app)"]
  Desktop -->|"Foundation.Process"| Emus["15 Standalone Emulators (RetroArch / Dolphin / PCSX2 / RPCS3 / Cemu / Azahar, etc.)"]
  Desktop <-->|"Lossless XMLDocument"| Data["ES-DE Single Source of Truth (~/ROMs · gamelist.xml · downloaded_media)"]
  ESDE <-->|"Write-locks desktop while running"| Data
  Emus -->|"Play count & time on exit"| Data
```

| Data Type | Path / File | CartridgeBay Responsibility |
| :--- | :--- | :--- |
| **Settings** | `~/ES-DE/settings/es_settings.xml` | Resolves `ROMDirectory` / `MediaDirectory` overrides (handles rootless ES-DE XML) |
| **ROMs** | `~/ROMs/<system>/` | Recursive scan; automatically hides `.cue`/`.m3u` companion tracks; drag-and-drop import |
| **Metadata** | `~/ES-DE/gamelists/<system>/gamelist.xml` | Lossless incremental updates via `XMLDocument` (preserves unknown tags & `<folder>` nodes) |
| **Artwork** | `~/ES-DE/downloaded_media/<system>/` | Async cached rendering & saving (`covers > 3dboxes > miximages > screenshots > titlescreens`) |
| **Launch Rules** | `es_systems.xml` & `es_find_rules.xml` | Merges bundled `ES-DE.app` rules (150+ systems) with `~/ES-DE/custom_systems/` overrides; falls back to **22 built-in systems** (including Saturn & PC Engine) without ES-DE |

> **Write-Lock Safety**: `ESDEProcessMonitor` observes `ES-DE.app` via `NSWorkspace` notifications. While ES-DE is running, all local `gamelist.xml` writes are locked with an in-app banner; once ES-DE exits, metadata automatically reloads.

---

## Features (V1 – V4)

- **5-Language Native Localization**
  - Full `.lproj/Localizable.strings` support for **Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), English (`en`), Japanese (`ja`), and Korean (`ko`)**, following macOS system language by default with an instant switcher in Settings.
- **OpenEmu-inspired Desktop Cover Wall (Keyboard & Gamepad Ready)**
  - Sidebar slices (*All Games*, *Favorites*, *Recently Played*, and per-system counts), genre filtering, instant search, sorting, live cover scaling, and a native macOS 14 `.inspector` panel.
  - Navigate covers with **arrow keys** + launch with `Return`, or use any connected controller (`GameController`): **D-Pad/left stick** to move, `A` to launch, `Y` to favorite, `L/R` to switch views, and `Home` for ES-DE Big Picture.
  - Built-in **Demo Mode** with 12 fictional original titles (zero copyrighted first-party assets) so anyone can explore the UI immediately.
- **In-App Update Checker**
  - Silently checks GitHub Releases on launch (toggleable in Settings) and shows a clean dismissible update banner when a newer version is available.
- **Seamless ES-DE Big Picture Handoff & Launcher**
  - Expands `%EMULATOR_*%`, `%CORE_*%`, `%ROM%`, `%STARTDIR%=%EMUDIR%`, `%EMUDIR%`, and strips directives like `%INJECT%=...` before launching via `Foundation.Process`.
  - Records play count, elapsed minutes, and last-played timestamp automatically when an emulator exits.
- **Drag-and-Drop ROM Classification & Import**
  - Accepts single files, multi-selections, and folders; groups `.cue`/`.bin` and `.m3u` multi-disc bundles automatically.
  - 3-tier classification: binary magic/archive inspection (Wii/GameCube `.iso`, `.rvz`, Mega Drive/PS1 `.bin`, ZIP local file headers) → unique extension match → confirmation sheet for ambiguous formats (`.chd`, `.iso`, `.zip`).
- **Lossless Metadata Editor & Custom Covers**
  - Edit display names (Unicode/CJK ready), decoupled scrape titles, genre, rating, release date, developer, publisher, player count, description, and custom cover artwork directly into ES-DE paths.
- **Built-in Scraper (Libretro Thumbnails, SteamGridDB, IGDB & ScreenScraper)**
  - Zero-config **Libretro Thumbnails** enabled by default, plus **SteamGridDB**, **IGDB**, and **ScreenScraper** with automatic multi-source fallback, No-Intro/Redump/FBNeo CRC32 DAT matching, and background auto-scraping after ROM import.
  - Credentials stay strictly local at `~/Library/Application Support/CartridgeBay/scraper_config.json` (`0600`).
- **Emulator Manager & RetroBat-Style Config Sync**
  - Detects installed versions and checks upstream releases for **15 standalone emulators + ES-DE**; picks architecture-aware GitHub Release assets (`arm64` / `x86_64` / Universal) with `/releases/latest` 404 fallback, installs (`.dmg` / `.zip` / `.tar.xz`) to `/Applications` (or `~/Applications`), and removes quarantine attributes.
  - Previews and losslessly patches fullscreen, aspect ratio, 3D resolution scale (`1x`–`4x`), integer scaling, VSync, language sync, and SDL2 controller auto-config across **7 emulators** (RetroArch / Dolphin / PCSX2 / DuckStation / PPSSPP / Azahar / Flycast) with automatic `.cartridgebay.bak` backups and one-click restore.
  - Built-in **Core & BIOS Health Check** (local-only, zero copyrighted files bundled): checks **9 BIOS/firmware targets** (including PS3 `PS3UPDAT.PUP`) plus installed RetroArch `.dylib` cores, with auto-download of missing cores on launch and official RetroArch asset/font bundles.
- **Save Manager & iCloud Symlink Sync**
  - Centralizes **12 save folders across 10 emulators** (RetroArch, Dolphin, PCSX2, DuckStation, PPSSPP, RPCS3, Cemu, Azahar, Flycast, and Vita3K) with timestamped snapshot backups and safe symlink syncing to iCloud Drive (or any cloud folder) preserving conflict copies under `.conflicts/` and original `.pre-cloud-*.bak` backups.

---

## Managed Emulators (15 Standalone Emulators + ES-DE)

| Emulator / Frontend | Systems | Version Check | One-Click Install | Config Preset Sync |
| :--- | :--- | :---: | :---: | :---: |
| **ES-DE** | Big Picture Frontend | Local | Official page | — |
| **RetroArch** | NES / SNES / GBA / N64 / MD / Arcade, etc. | ✅ | ✅ Metal Universal DMG | ✅ `retroarch.cfg` |
| **Dolphin** | GameCube / Wii | ✅ | Official page | ✅ `Dolphin.ini` / `GFX.ini` |
| **PCSX2** | PlayStation 2 | ✅ | ✅ GitHub Release | ✅ `PCSX2.ini` |
| **DuckStation** | PlayStation 1 | ✅ | ✅ GitHub Release | ✅ `settings.ini` |
| **PPSSPP** | PlayStation Portable | ✅ | Official page | ✅ `ppsspp.ini` |
| **Snes9x** | Super Nintendo (Standalone) | ✅ | ✅ GitHub Release | — |
| **RPCS3** | PlayStation 3 | ✅ | ✅ GitHub Release (arch-aware) | — |
| **Cemu** | Wii U | ✅ | ✅ GitHub Release | — |
| **Azahar** | Nintendo 3DS | ✅ | ✅ GitHub Release | ✅ `qt-config.ini` |
| **melonDS** | Nintendo DS / DSi | ✅ | ✅ GitHub Release | — |
| **mGBA** | Game Boy / GBC / GBA | ✅ | ✅ GitHub Release | — |
| **Flycast** | Dreamcast / NAOMI / Atomiswave | ✅ | ✅ GitHub Release | ✅ `emu.cfg` |
| **xemu** | Microsoft Xbox (Original) | ✅ | ✅ GitHub Release | — |
| **ares** | High-accuracy multi-system (NES / SNES / N64 / MD / Saturn / PCE) | ✅ | ✅ GitHub Release | — |
| **Vita3K** | PlayStation Vita | ✅ | ✅ GitHub Release | — |

---

## Quick Start

### Option 1: Homebrew Cask (Recommended)

```bash
brew install --cask BingQueen/tap/cartridgebay
```

> Every GitHub Release automatically builds and attaches `cartridgebay.rb` with the exact SHA-256 checksum (template at [`packaging/homebrew/cartridgebay.rb`](packaging/homebrew/cartridgebay.rb)).

### Option 2: Download Prebuilt Universal DMG

1. Grab `CartridgeBay-*.dmg` from [Releases](https://github.com/BingQueen/CartridgeBay/releases) or the latest [macOS CI workflow run](https://github.com/BingQueen/CartridgeBay/actions/workflows/macos-ci.yml) (`arm64` + `x86_64`, requires **macOS 14.0+**).
2. Drag `CartridgeBay.app` into `/Applications`.
3. Because community builds are currently ad-hoc signed (not notarized), run this once if Gatekeeper blocks first launch:

```bash
xattr -cr /Applications/CartridgeBay.app
```

### Option 3: Build from Source on macOS

```bash
# Run core unit tests via SwiftPM
swift test

# Generate the Xcode project and open it
brew install xcodegen   # skip if already installed
xcodegen generate
open CartridgeBay.xcodeproj
```

### Scraper Credentials

**Libretro Thumbnails** works out of the box with zero configuration. Optionally configure additional sources in **Settings → Scraper**:
- **SteamGridDB**: Free API key via Steam login at https://www.steamgriddb.com/profile/preferences/api.
- **IGDB (Twitch)**: Create a free app at https://dev.twitch.tv/console/apps and enter your `Client ID` and `Client Secret`.
- **ScreenScraper**: Enter your `Dev ID` and `Dev Password` (account credentials optional for higher daily quotas).

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘I` | Import ROM files or folders |
| `⌘E` | Edit selected game metadata |
| `⌘⌫` | Move selected game(s) to Trash |
| `⌘R` | Rescan ROMs and `gamelist.xml` |
| `⌘⇧S` | Scrape missing covers in current view |
| `⌘⇧E` | Open Emulator & Config Center |
| `⌘⇧V` | Open Save Manager & iCloud Sync |
| `⌘⇧B` | Hide desktop window & launch ES-DE Big Picture |
| `⌘⌥I` | Toggle inspector panel |
| `← ↑ ↓ →` / `Return` | Navigate cover wall & launch selected game |

---

## Legal Disclaimer

- CartridgeBay is **solely a local game launcher and library manager**.
- This repository **does not contain, distribute, or link to** any game ROMs, BIOS files, firmware, decryption keys, or copyrighted third-party artwork.
- Demo Mode uses exclusively fictional original titles.
- Licensed under the [MIT License](LICENSE). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for upstream emulator licenses and third-party API notices.
