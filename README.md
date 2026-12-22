# RetroMac

[![macOS CI](https://github.com/BingQueen/RetroMac/actions/workflows/macos-ci.yml/badge.svg)](https://github.com/BingQueen/RetroMac/actions/workflows/macos-ci.yml)
[![Latest Release](https://img.shields.io/github/v/release/BingQueen/RetroMac?include_prereleases&sort=semver)](https://github.com/BingQueen/RetroMac/releases)

**Native macOS retro game library & emulator frontend powered by ES-DE as the single source of truth.**

> OpenEmu 的桌面颜值 + RetroBat 的省心管理 + ES-DE 的大屏体验 — 免费、开源、非沙盒分发。

---

## 核心架构

RetroMac 采用三层设计，不维护底层模拟器核心，彻底避开协议纠纷与单人维护黑洞：

1. **桌面端 UI（`RetroMacApp`，SwiftUI 原生，macOS 14+）**
   - 键鼠友好的 OpenEmu 风格封面墙、侧边栏筛选、实时搜索、排序、封面缩放与右侧 `.inspector` 详情栏。
   - 内置**演示模式**（12 款原创示例游戏，不含任何受版权保护的第三方第一方资源），零配置即可预览界面。
2. **大屏端 UI（直接调用 `ES-DE.app`）**
   - 点击工具栏「大屏模式」（或快捷键 `⌘⇧B`）时自动隐藏桌面端并唤起 `ES-DE.app`。
   - ES-DE 退出后自动切回桌面端，并重新同步 `gamelist.xml`。
3. **后台胶水层（`RetroMacCore`，纯 `Foundation` 模块）**
   - 解析 `es_settings.xml`、`es_systems.xml`、`es_find_rules.xml`（自动合并 `ES-DE.app` 内置规则与 `~/ES-DE/custom_systems/` 自定义覆盖）。
   - 解析 `%EMULATOR_*%`、`%CORE_*%`、`%ROM%`、`%STARTDIR%=%EMUDIR%` 等占位符并通过 `Foundation.Process` 静默唤起外部独立模拟器。
   - 模拟器退出后自动记录游玩次数、累计时长与最近游玩时间。

---

## 单一数据源原则（ES-DE）

| 数据类型 | 复用路径 / 文件 | RetroMac 职责 |
| :--- | :--- | :--- |
| **配置文件** | `~/ES-DE/settings/es_settings.xml` | 读取 `ROMDirectory` / `MediaDirectory` 等覆盖路径（兼容无根节点 XML） |
| **ROM 文件** | `~/ROMs/<系统名>/`（或 `es_settings.xml` 指定路径） | 递归扫描展示；支持子目录与双击启动 |
| **游戏元数据** | `~/ES-DE/gamelists/<系统名>/gamelist.xml` | 使用 `XMLDocument` **无损增量写回**，保留未知标签、`<folder>` 与其他节点 |
| **封面与媒体** | `~/ES-DE/downloaded_media/<系统名>/` | 按 `covers > 3dboxes > miximages > screenshots > titlescreens` 优先级异步缓存渲染 |
| **启动规则** | `ES-DE.app/.../systems/macos/es_systems.xml` & `es_find_rules.xml` | 与 `~/ES-DE/custom_systems/` 合并解析各机种启动模板与模拟器路径 |

> **关键防覆盖机制**：`ESDEProcessMonitor` 通过 `NSWorkspace` 监听 `ES-DE.app` 启动/退出事件。一旦检测到 ES-DE 正在运行，RetroMac 会**全局锁定本地 `gamelist.xml` 写入**并显示只读横幅；等 ES-DE 退出后自动重新读取刷新。

---

## 在 macOS 上构建与运行

### 环境要求
- macOS 14 (Sonoma) 或更高版本
- Xcode 15+（Swift 5.9+）
- 可选：[XcodeGen](https://github.com/yonaskolb/XcodeGen)（用于生成 `.xcodeproj`）

### 1. 运行核心单元测试（SwiftPM）

```bash
swift test
```

### 2. 生成 Xcode 工程并运行应用

```bash
brew install xcodegen   # 如已安装可跳过
xcodegen generate
open RetroMac.xcodeproj
```

或在命令行直接编译 Release 版：

```bash
xcodebuild -project RetroMac.xcodeproj -scheme RetroMac -configuration Release CODE_SIGNING_ALLOWED=NO build
```

### 3. CI / 自动打包 DMG 与发版

仓库包含两条 GitHub Actions 流水线（均运行在 `macos-15`，编译 `arm64 + x86_64` Universal 二进制并执行由内向外的 Ad-hoc 签名校验）：

- [`.github/workflows/macos-ci.yml`](.github/workflows/macos-ci.yml)：推送到 `main`、提交 PR 或手动触发时，执行 `swift test --parallel`、`xcodegen generate`、编译 Release `.app`，并上传 `RetroMac.dmg` 与 `.sha256` artifact（保留 14 天）。
- [`.github/workflows/release.yml`](.github/workflows/release.yml)：推送 `v*` 标签（例如 `git tag v0.1.0 && git push origin v0.1.0`）时，自动打包 `RetroMac-<version>-macOS.dmg` 及校验和并发布 GitHub Release（也支持手动 `workflow_dispatch` 进行演练构建）。

> **提示（未公证社区构建）**：从 CI / Release 下载的 `RetroMac.app` 拖入 `/Applications` 后，若首次打开被 macOS Gatekeeper 拦截（提示“无法验证开发者”或“已损坏”），可在终端执行：
>
> ```bash
> xattr -cr /Applications/RetroMac.app
> ```

---

## 工程结构

```text
RetroMac/
├── .github/workflows/macos-ci.yml
├── Config/
│   ├── Info.plist
│   └── RetroMac.entitlements          # 显式关闭 App Sandbox
├── Package.swift                      # SwiftPM 配置 (macOS 14+)
├── project.yml                        # XcodeGen 工程描述
├── Sources/
│   ├── RetroMacCore/                  # 纯 Foundation (+ CryptoKit) 核心库
│   │   ├── Emulators/                 # EmulatorCatalog / UpdateChecker / Installer / ConfigPatcher / ConfigSync
│   │   ├── Importing/                 # ROMImportClassifier / ROMImporter
│   │   ├── Models/
│   │   ├── Parsers/                   # es_settings / es_systems / es_find_rules / gamelist.xml
│   │   ├── Scraping/                  # IGDB / ScreenScraper / ROMTitleCleaner / GameScraperService
│   │   ├── Services/                  # ROMScanner / MediaResolver / LaunchCommandBuilder / WriteLockGuard
│   │   └── Support/                   # DemoLibraryGenerator
│   └── RetroMacApp/                   # 原生 SwiftUI 桌面端
│       ├── Services/                  # ESDEProcessMonitor / GameLaunchService / CoverImageCache
│       ├── ViewModels/                # LibraryViewModel
│       ├── Views/                     # Sidebar / CoverWall / Inspector / Import / Editor / Scrape / EmulatorManager / Settings
│       └── RetroMacApp.swift
└── Tests/
    └── RetroMacCoreTests/             # XCTest 单元测试
```

---

## 迭代路线

- [x] **V1（MVP）**：ES-DE 数据源读取、OpenEmu 风格封面墙、双击唤起外部模拟器、游玩记录无损写回、一键切入 ES-DE 大屏模式、进程监听与写入锁、GitHub Actions CI/DMG 打包。
- [x] **V2（日常好用）**：
  - 拖拽 ROM / 文件夹导入（`.cue`/`.bin`、`.m3u` 成组归类，ZIP/ISO/RVZ/BIN 光盘头识别，共有后缀弹窗确认，支持复制/移动与冲突策略）。
  - 桌面端直接编辑中文显示名、类型/分类、评分、发售日、开发商、发行商、玩家人数、简介与自定义封面（无损写回 ES-DE）。
  - 内置封面与元数据刮削器（支持 **IGDB / Twitch** 与 **ScreenScraper**，自动识别 CRC/MD5/SHA1，支持中文优先，结果直接按 ES-DE 规范落盘 `downloaded_media` 与 `gamelist.xml`）。
- [x] **V3（进阶省心）**：
  - 模拟器安装与更新中心（ES-DE、RetroArch、Dolphin、PCSX2、DuckStation、PPSSPP、Snes9x），自动检测本地版本与上游更新，支持直链 `.dmg` / `.zip` / `.tar.xz` 一键下载、解压安装到 `/Applications`（或 `~/Applications`）并自动清除 quarantine 隔离属性。
  - RetroBat 风格统一配置预设同步：预览并无损注入 RetroArch、Dolphin、PCSX2、DuckStation、PPSSPP 的全屏、画面比例、3D 渲染倍率、整数缩放、VSync 与 SDL2 手柄自动映射，首次写入自动生成 `.retromac.bak` 备份并支持一键恢复。

### 刮削器凭据配置

前往「设置 → 刮削器」填写即可使用（凭据仅保存在本地 `~/Library/Application Support/RetroMac/scraper_config.json`，权限 `0600`）：

- **IGDB (Twitch)**：在 https://dev.twitch.tv 创建免费应用，填入 `Client ID` 与 `Client Secret`。
- **ScreenScraper**：填入 `Dev ID` 与 `Dev Password`，可选填入个人账号以提升每日请求配额。

---

## 合规与免责声明

- RetroMac **仅提供本地游戏启动与媒体库管理前端**。
- 本仓库**不包含、不分发、也不提供**任何游戏 ROM、BIOS、固件、解密密钥或下载源链接。
- 演示模式数据全部为虚构原创示例条目，不包含受版权保护的第三方商业游戏封面或商标。
- 项目采用 [MIT License](LICENSE) 开源协议。
