<div align="center">
  <img src="docs/assets/icon.png" width="112" height="112" alt="CartridgeBay Icon" />
  <h1>CartridgeBay</h1>
  <p><strong>macOS 原生复古游戏整合与模拟器前端 — 以 ES-DE 为唯一数据源</strong></p>
  <p>OpenEmu 的桌面颜值 · RetroBat 的省心管理 · ES-DE 的大屏体验</p>
  <p>
    <a href="README.md">English</a> · <strong>简体中文</strong>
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

## 为什么做 CartridgeBay？

在 macOS 上玩复古游戏，一直缺一个**既像原生 Mac 应用一样精致、又像 RetroBat 一样省心、同时还能无缝衔接手柄大屏体验**的开源前端：

- **不碰底层核心维护**：把模拟核心与大屏主题生态交给 RetroArch / 独立模拟器 / ES-DE，彻底避开协议纠纷与单人维护黑洞。
- **单一数据源，桌面与大屏零割裂**：直接读写 ES-DE 的 `~/ROMs`、`gamelist.xml`、`downloaded_media`、`es_systems.xml` 与 `es_find_rules.xml`，不维护第二套数据库。
- **原生 SwiftUI · 零第三方依赖 · 非沙盒分发**：纯 `SwiftUI` + `Foundation`，支持 `arm64 + x86_64` Universal 构建。

---

## 架构总览

```mermaid
flowchart LR
  User["键鼠 / 手柄用户"] --> Desktop["桌面端 UI (SwiftUI 原生)"]
  Desktop -->|"⌘⇧B 一键切换 (自动隐藏)"| ESDE["大屏端 (ES-DE.app)"]
  Desktop -->|"Process 静默启动"| Emus["15 款外部独立模拟器 (RetroArch / Dolphin / PCSX2 / RPCS3 / Cemu / Azahar 等)"]
  Desktop <-->|"无损读写 (XMLDocument)"| Data["ES-DE 单一数据源 (~/ROMs · gamelist.xml · downloaded_media)"]
  ESDE <-->|"运行期间锁定桌面写入"| Data
  Emus -->|"退出自动统计时长与次数"| Data
```

| 数据类型 | 复用路径 / 文件 | CartridgeBay 职责 |
| :--- | :--- | :--- |
| **配置文件** | `~/ES-DE/settings/es_settings.xml` | 读取 `ROMDirectory` / `MediaDirectory` 覆盖路径（兼容无根节点 XML） |
| **ROM 文件** | `~/ROMs/<系统名>/` | 递归扫描展示；自动隐藏 `.cue`/`.m3u` 伴随轨，支持拖拽导入归类 |
| **游戏元数据** | `~/ES-DE/gamelists/<系统名>/gamelist.xml` | `XMLDocument` **无损增量写回**，保留未知标签、`<folder>` 等节点 |
| **封面与媒体** | `~/ES-DE/downloaded_media/<系统名>/` | 按 `covers > 3dboxes > miximages > screenshots > titlescreens` 优先级异步渲染与落盘 |
| **启动规则** | `es_systems.xml` & `es_find_rules.xml` | 合并 `ES-DE.app` 内置规则（150+ 机种）与 `~/ES-DE/custom_systems/` 覆盖；未安装 ES-DE 时自动回退到 **22 个内置机种**（含 Saturn / PC Engine） |

> **关键防覆盖机制**：`ESDEProcessMonitor` 通过 `NSWorkspace` 监听 `ES-DE.app` 启停。只要 ES-DE 正在运行，CartridgeBay 会**全局锁定本地 `gamelist.xml` 写入**并弹出只读提示；等 ES-DE 退出后自动重新读取刷新。

---

## 核心功能（V1 – V4）

- **多语言本地化（5 种语言）**
  - 原生 `.lproj/Localizable.strings` 完整适配**简体中文、繁體中文、English、日本語、한국어**，默认跟随 macOS 系统语言，也支持在「设置 → 通用与路径」中实时切换。
- **OpenEmu 风格原生封面墙（含键盘 & 手柄操控）**
  - 侧边栏按「全部游戏 / 我的收藏 / 最近游玩 / 机种」浏览，工具栏支持**分类筛选、实时搜索、多种排序、封面缩放**与右侧 `.inspector` 详情栏。
  - 支持**键盘方向键**游走封面 + `Return` 启动；连接手柄后（Apple `GameController`）自动支持**十字键/左摇杆选封面、`A` 启动、`Y` 收藏、`L/R` 切分类、`Home` 一键切 ES-DE 大屏**。
  - 内置**演示模式**（12 款虚构原创示例条目，零受版权保护的第三方素材），空库也能一键体验。
- **应用内检查更新**
  - 启动时静默检查 GitHub Releases 最新版本（可在设置中关闭），有更新时顶部弹出非打扰横幅并支持直链下载。
- **ES-DE 大屏无缝联动与启动胶水层**
  - 解析 `%EMULATOR_*%`、`%CORE_*%`、`%ROM%`、`%STARTDIR%=%EMUDIR%` 等占位符（自动剥离 `%INJECT%=...` 等控制指令），通过 `Foundation.Process` 静默唤起外部模拟器。
  - 模拟器退出后自动记录游玩次数、累计时长与最近游玩时间。
- **拖拽 ROM 智能识别与成组导入**
  - 支持拖入单文件、多文件、文件夹，自动把 `.cue`/`.bin`、`.m3u` 多碟文件绑定成组迁移，并支持 3DS `.cia` / PS3 `.pkg` 安装包自动入库。
  - **三层识别**：光盘/卡带魔数与归档头检测（Wii/GC `.iso`、`.rvz`、Mega Drive/PS1 `.bin`、ZIP 内部文件头）→ 唯一后缀直判 → 共有后缀弹窗确认。
- **桌面端无损编辑 + 自定义封面**
  - 显示名称与刮削匹配名独立存储，可直接修改中文显示名、类型/分类、评分、发售日、开发商、发行商、玩家人数、简介与封面图，原样写回 ES-DE 目录。
- **内置封面与元数据刮削器（Libretro / SteamGridDB / IGDB / ScreenScraper）**
  - 默认内置免配置的 **Libretro 官方图库**，支持 No-Intro / Redump / FBNeo CRC32 自动匹配、多源级联降级与导入 ROM 后后台自动刮削。
  - API 凭据仅保存在本地 `~/Library/Application Support/CartridgeBay/scraper_config.json`（权限 `0600`）。
- **模拟器与配置中心（RetroBat 模式）**
  - 内置 **15 款独立模拟器 + ES-DE** 的本地版本检测与上游更新查询，支持按宿主架构（`arm64` / `x86_64` / Universal）优选安装包，自动解压安装到 `/Applications`（或便携 `emulators/` 目录）并清除 quarantine 属性。
  - 安全预览并无损同步 **7 款模拟器**（RetroArch / Dolphin / PCSX2 / DuckStation / PPSSPP / Azahar / Flycast）的全屏、画面比例、3D 渲染倍率（`1x`–`4x`）、整数缩放、VSync、语言与 SDL2 手柄自动映射，首次写入自动生成 `.cartridgebay.bak` 备份并支持一键恢复。
  - 内置**核心与 BIOS 体检**（纯本地检测，不附带版权文件）：扫描 **9 项**常见 BIOS / 固件目录（含 PS3 `PS3UPDAT.PUP`）与 RetroArch `.dylib` 核心安装状态，支持启动自动下载缺失核心与一键下载 RetroArch 官方素材/中文字体包。
- **存档集中管理与 iCloud 云同步**
  - 汇总 RetroArch、Dolphin、PCSX2、DuckStation、PPSSPP、RPCS3、Cemu、Azahar、Flycast、Vita3K 等 **10 款模拟器 / 12 处存档目录**，支持一键时间戳快照备份，或通过符号链接无缝同步到 iCloud Drive / 任意云盘（自动合并新旧文件、冲突留档 `.conflicts/`、原目录保留 `.pre-cloud-*.bak`）。

---

## 支持的模拟器矩阵（15 款独立模拟器 + ES-DE）

| 模拟器 / 前端 | 覆盖机种 | 版本检测 | 一键安装 / 更新 | 配置预设同步 |
| :--- | :--- | :---: | :---: | :---: |
| **ES-DE** | 大屏手柄前端 | 本地检测 | 官网下载 | — |
| **RetroArch** | NES / SNES / GBA / N64 / MD / Arcade 等 | ✅ | ✅ Metal Universal DMG | ✅ `retroarch.cfg` |
| **Dolphin** | GameCube / Wii | ✅ | 官网下载 | ✅ `Dolphin.ini` / `GFX.ini` |
| **PCSX2** | PlayStation 2 | ✅ | ✅ GitHub Release | ✅ `PCSX2.ini` |
| **DuckStation** | PlayStation 1 | ✅ | ✅ GitHub Release | ✅ `settings.ini` |
| **PPSSPP** | PlayStation Portable | ✅ | 官网下载 | ✅ `ppsspp.ini` |
| **Snes9x** | Super Nintendo（独立版） | ✅ | ✅ GitHub Release | — |
| **RPCS3** | PlayStation 3 | ✅ | ✅ GitHub Release（按架构选包） | — |
| **Cemu** | Wii U | ✅ | ✅ GitHub Release | — |
| **Azahar** | Nintendo 3DS | ✅ | ✅ GitHub Release | ✅ `qt-config.ini` |
| **melonDS** | Nintendo DS / DSi | ✅ | ✅ GitHub Release | — |
| **mGBA** | Game Boy / GBC / GBA | ✅ | ✅ GitHub Release | — |
| **Flycast** | Dreamcast / NAOMI / Atomiswave | ✅ | ✅ GitHub Release | ✅ `emu.cfg` |
| **xemu** | Microsoft Xbox（初代） | ✅ | ✅ GitHub Release | — |
| **ares** | 多机种高精度（NES / SNES / N64 / MD / Saturn / PCE） | ✅ | ✅ GitHub Release | — |
| **Vita3K** | PlayStation Vita | ✅ | ✅ GitHub Release | — |

---

## 快速开始

### 方式一：Homebrew Cask 安装（推荐）

```bash
brew install --cask BingQueen/tap/cartridgebay
```

> Release 流水线会自动生成带 SHA-256 校验值的 `cartridgebay.rb` 并附在每次 Release 附件中；模板见 [`packaging/homebrew/cartridgebay.rb`](packaging/homebrew/cartridgebay.rb)。

### 方式二：下载预编译 Universal DMG

1. 前往 [Releases](https://github.com/BingQueen/CartridgeBay/releases) 或最新 [Actions 构建](https://github.com/BingQueen/CartridgeBay/actions/workflows/macos-ci.yml) 下载 `CartridgeBay-*.dmg`（支持 Apple Silicon `arm64` 与 Intel `x86_64`，要求 **macOS 14.0+**）。
2. 将 `CartridgeBay.app` 拖入 `/Applications`。
3. 本构建为**未公证社区开源构建**（Ad-hoc 签名）。首次打开若被 macOS Gatekeeper 拦截，在终端执行：

```bash
xattr -cr /Applications/CartridgeBay.app
```

### 方式三：在 macOS 本地源码编译

```bash
# 运行核心库单元测试（SwiftPM）
swift test

# 生成 Xcode 工程并运行应用
brew install xcodegen   # 如已安装可跳过
xcodegen generate
open CartridgeBay.xcodeproj
```

### 刮削器 API 凭据配置

**Libretro 官方图库**开箱即用无需配置。如需补充高清封面或中文简介，可前往「设置 → 刮削器」选配：
- **SteamGridDB**：通过 Steam 登录免费获取 API Key：https://www.steamgriddb.com/profile/preferences/api
- **IGDB (Twitch)**：在 https://dev.twitch.tv/console/apps 注册免费应用，填入 `Client ID` 与 `Client Secret`。
- **ScreenScraper**：填入 `Dev ID` 与 `Dev Password`；可选填入个人账号以提升每日请求配额。

---

## 常用快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘I` | 导入 ROM 文件或文件夹 |
| `⌘E` | 编辑当前选中游戏信息 |
| `⌘⌫` | 将选中游戏移入废纸篓 |
| `⌘R` | 重新扫描 ROM 与 `gamelist.xml` |
| `⌘⇧S` | 批量刮削当前视图缺失封面 |
| `⌘⇧E` | 打开模拟器与配置中心 |
| `⌘⇧V` | 打开存档管理与 iCloud 云同步 |
| `⌘⇧B` | 隐藏桌面端并进入 ES-DE 大屏模式 |
| `⌘⌥I` | 显示 / 隐藏右侧详情栏 |
| `← ↑ ↓ →` / `Return` | 封面墙方向键移动与回车启动游戏 |

---

## 工程结构

```text
CartridgeBay/
├── .github/workflows/
│   ├── macos-ci.yml                   # Push / PR 持续集成与 DMG 打包
│   └── release.yml                    # v* 标签自动发布（自动识别 --prerelease）
├── Config/
│   ├── Assets.xcassets/               # macOS AppIcon 图标集
│   ├── Localization/                  # 5 语言本地化（en / zh-Hans / zh-Hant / ja / ko）
│   ├── Info.plist
│   └── CartridgeBay.entitlements      # 显式关闭 App Sandbox
├── docs/assets/icon.png               # README 展示图标
├── packaging/homebrew/cartridgebay.rb # Homebrew Cask 模板
├── Package.swift                      # SwiftPM 配置 (macOS 14+)
├── project.yml                        # XcodeGen 工程描述
├── Sources/
│   ├── CartridgeBayCore/              # 纯 Foundation 核心库
│   │   ├── Emulators/                 # 目录 / 更新检测 / 安装器 / 配置同步 / 核心与 BIOS 体检
│   │   ├── Importing/                 # ROM 魔数识别器 / 成组导入器 / CIA & PKG 安装器
│   │   ├── Models/
│   │   ├── Parsers/                   # es_settings / es_systems / es_find_rules / gamelist.xml
│   │   ├── Saves/                     # SaveSyncService（快照备份与 iCloud 符号链接）
│   │   ├── Scraping/                  # Libretro / SteamGridDB / IGDB / ScreenScraper / DAT CRC32
│   │   ├── Services/                  # ROMScanner / MediaResolver / LaunchCommandBuilder / GameDeletionService / AppUpdateChecker
│   │   └── Support/                   # DemoLibraryGenerator / CartridgeBayLocalization
│   └── CartridgeBayApp/               # 原生 SwiftUI 桌面端
│       ├── Services/                  # ESDEProcessMonitor / GameLaunchService / CoverImageCache / GamepadNavigationService
│       ├── ViewModels/                # LibraryViewModel
│       ├── Views/                     # Sidebar / CoverWall / Inspector / Import / Editor / Scrape / EmulatorManager / SaveManager / Settings / SetupWizard
│       └── CartridgeBayApp.swift
└── Tests/
    └── CartridgeBayCoreTests/         # XCTest 单元测试套件
```

---

## 合规与免责声明

- CartridgeBay **仅提供本地游戏启动与媒体库管理前端**。
- 本仓库**不包含、不分发、也不提供**任何游戏 ROM、BIOS、固件、解密密钥或下载源链接。
- 演示模式数据全部为虚构原创示例条目，不包含受版权保护的第三方商业游戏封面或商标。
- 项目采用 [MIT License](LICENSE) 开源协议；第三方模拟器与外部 API 声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
