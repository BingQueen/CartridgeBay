import AppKit
import CartridgeBayCore
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        let _ = viewModel.localizationRevision

        TabView {
            GeneralSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label(CartridgeBayL10n.tr("settings.tab.general", "通用与路径"), systemImage: "folder.badge.gearshape")
                }

            EmulatorsSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label(CartridgeBayL10n.tr("settings.tab.emulators", "模拟器检测"), systemImage: "cpu")
                }

            ScraperSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label(CartridgeBayL10n.tr("settings.tab.scraper", "刮削器"), systemImage: "sparkles")
                }
        }
        .frame(width: 620, height: 500)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        let _ = viewModel.localizationRevision

        Form {
            Section(CartridgeBayL10n.tr("settings.sectionLanguage", "界面语言")) {
                Picker(CartridgeBayL10n.tr("settings.language", "语言"), selection: $viewModel.appLanguage) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
            }

            Section(CartridgeBayL10n.tr("settings.sectionStorageMode", "运行模式与便携目录")) {
                Picker(CartridgeBayL10n.tr("settings.storageMode", "运行模式"), selection: $viewModel.storageMode) {
                    Text(CartridgeBayL10n.tr("settings.modePortable", "Portable 便携模式")).tag(StorageMode.portable)
                    Text(CartridgeBayL10n.tr("settings.modeStandard", "标准系统模式")).tag(StorageMode.standard)
                }

                if viewModel.storageMode == .portable {
                    pathRow(
                        title: CartridgeBayL10n.tr("settings.portableRoot", "便携根目录"),
                        placeholder: PortableWorkspaceLayout.defaultRootDirectory().path,
                        effectivePath: ESDEPaths.expandTilde(in: viewModel.portableRootPath).path,
                        text: $viewModel.portableRootPath,
                        chooseDirectories: true
                    )
                }

                HStack {
                    if viewModel.isESDEBundled {
                        Label(CartridgeBayL10n.tr("settings.esdeBundled", "ES-DE 已内置于 App"), systemImage: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if viewModel.isESDEInstalled {
                        Label(CartridgeBayL10n.tr("settings.esdeDetected", "已检测到外部 ES-DE"), systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label(CartridgeBayL10n.tr("settings.esdeMissing", "未检测到 ES-DE"), systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    Button(CartridgeBayL10n.tr("settings.reopenWizard", "重新运行启动向导…")) {
                        viewModel.presentSetupWizard()
                    }
                }
            }

            Section(CartridgeBayL10n.tr("settings.sectionPaths", "目录覆盖（留空则按当前模式自动解析）")) {
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathROMs", "ROM 目录"),
                    placeholder: CartridgeBayL10n.tr("settings.autoFromSettings", "自动解析"),
                    effectivePath: viewModel.paths.romsDirectory.path,
                    text: $viewModel.romsPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathBIOS", "BIOS 目录"),
                    placeholder: CartridgeBayL10n.tr("settings.autoFromSettings", "自动解析"),
                    effectivePath: viewModel.paths.biosDirectory?.path ?? CartridgeBayL10n.tr("settings.nativeEmulatorDirs", "各模拟器默认目录"),
                    text: $viewModel.biosPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathEmulators", "模拟器目录"),
                    placeholder: CartridgeBayL10n.tr("settings.autoFromSettings", "自动解析"),
                    effectivePath: viewModel.effectiveEmulatorsInstallDirectory.path,
                    text: $viewModel.emulatorsPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathESDEData", "ES-DE 数据目录"),
                    placeholder: "~/ES-DE",
                    effectivePath: viewModel.paths.esdeDataDirectory.path,
                    text: $viewModel.esdeDataPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathMedia", "媒体封面目录"),
                    placeholder: CartridgeBayL10n.tr("settings.autoFromSettings", "自动解析"),
                    effectivePath: viewModel.paths.mediaDirectory.path,
                    text: $viewModel.mediaPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: CartridgeBayL10n.tr("settings.pathESDEApp", "ES-DE 应用"),
                    placeholder: "/Applications/ES-DE.app",
                    effectivePath: viewModel.paths.esdeAppURL.path,
                    text: $viewModel.esdeAppPathOverride,
                    chooseDirectories: false,
                    allowAppsOnly: true
                )
            }

            Section(CartridgeBayL10n.tr("settings.sectionUpdates", "应用更新")) {
                Toggle(CartridgeBayL10n.tr("settings.autoCheckUpdates", "启动时自动检查 CartridgeBay 更新"), isOn: $viewModel.autoCheckAppUpdates)
                HStack {
                    Text(CartridgeBayL10n.fmt("settings.currentVersion", "当前版本：%@", viewModel.currentAppVersion))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(
                        viewModel.isCheckingAppUpdate
                            ? CartridgeBayL10n.tr("emulator.checking", "正在检查…")
                            : CartridgeBayL10n.tr("settings.checkNow", "立即检查更新")
                    ) {
                        Task {
                            await viewModel.checkForAppUpdates(userInitiated: true)
                        }
                    }
                    .disabled(viewModel.isCheckingAppUpdate)
                }
            }

            Section {
                HStack {
                    Button(CartridgeBayL10n.tr("settings.resetAuto", "恢复自动检测")) {
                        viewModel.resetPathOverrides()
                    }
                    Spacer()
                    Button(CartridgeBayL10n.tr("settings.rescanNow", "立即重新扫描")) {
                        Task {
                            await viewModel.loadLibrary()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private func pathRow(
        title: String,
        placeholder: String,
        effectivePath: String,
        text: Binding<String>,
        chooseDirectories: Bool,
        allowAppsOnly: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(title, text: text, prompt: Text(placeholder))
                Button(CartridgeBayL10n.tr("common.choose", "选择…")) {
                    if let chosen = pickPath(
                        chooseDirectories: chooseDirectories,
                        allowAppsOnly: allowAppsOnly
                    ) {
                        text.wrappedValue = chosen.path
                    }
                }
            }
            Text(CartridgeBayL10n.fmt("settings.effectivePath", "当前生效：%@", effectivePath))
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func pickPath(chooseDirectories: Bool, allowAppsOnly: Bool) -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = chooseDirectories
        panel.canChooseFiles = !chooseDirectories
        if allowAppsOnly {
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            panel.treatsFilePackagesAsDirectories = false
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

private struct EmulatorsSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        let _ = viewModel.localizationRevision
        let builder = viewModel.makeLaunchCommandBuilder()

        VStack(spacing: 0) {
            HStack {
                Text(CartridgeBayL10n.tr("settings.emulatorsHeader", "管理已安装模拟器、检查更新或一键同步画质/手柄预设"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(CartridgeBayL10n.tr("settings.openEmulatorCenter", "打开模拟器与配置中心…")) {
                    viewModel.openEmulatorManager()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            List {
                if viewModel.systems.isEmpty {
                    Text(CartridgeBayL10n.tr("settings.noSystemsLoaded", "尚未加载机种配置，请先返回主界面刷新媒体库。"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.systems) { system in
                        Section(system.fullName) {
                            ForEach(system.commands) { command in
                                let available = builder.isEmulatorAvailable(
                                    for: command,
                                    findRules: viewModel.findRules
                                )
                                HStack {
                                    Image(systemName: available ? "checkmark.circle.fill" : "exclamationmark.circle")
                                        .foregroundStyle(available ? .green : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(command.label)
                                                .font(.callout.weight(.medium))
                                            Text(command.sourceBadgeTitle)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(command.isRetroArchCore ? Color.indigo : Color.teal)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(
                                                    (command.isRetroArchCore ? Color.indigo : Color.teal).opacity(0.14),
                                                    in: Capsule()
                                                )
                                        }
                                        Text(command.template)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(
                                        available
                                            ? CartridgeBayL10n.tr("settings.detected", "已检测到")
                                            : CartridgeBayL10n.tr("settings.notInstalled", "未安装")
                                    )
                                        .font(.caption)
                                        .foregroundStyle(available ? .green : .secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct ScraperSettingsTab: View {
    let viewModel: LibraryViewModel
    @State private var draft: ScraperConfiguration

    init(viewModel: LibraryViewModel) {
        self.viewModel = viewModel
        _draft = State(initialValue: viewModel.scraperConfig)
    }

    var body: some View {
        let _ = viewModel.localizationRevision

        Form {
            Section(CartridgeBayL10n.tr("settings.scraper.sectionGeneral", "通用设置")) {
                Picker(CartridgeBayL10n.tr("settings.scraper.provider", "元数据来源"), selection: $draft.provider) {
                    ForEach(ScraperProviderKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                Picker(CartridgeBayL10n.tr("settings.scraper.langPref", "语言偏好"), selection: $draft.languagePreference) {
                    ForEach(ScraperLanguagePreference.allCases) { pref in
                        Text(pref.title).tag(pref)
                    }
                }
                Toggle(CartridgeBayL10n.tr("settings.scraper.overwriteMedia", "覆盖已有封面与截图"), isOn: $draft.overwriteExistingMedia)
                Toggle(CartridgeBayL10n.tr("settings.scraper.overwriteMeta", "覆盖已有游戏名与简介"), isOn: $draft.overwriteExistingMetadata)
                Toggle(CartridgeBayL10n.tr("settings.scraper.autoAfterImport", "导入 ROM 后后台自动匹配刮削封面"), isOn: $draft.autoScrapeAfterImport)
                Toggle(CartridgeBayL10n.tr("settings.scraper.multiSourceFallback", "当前源未命中时自动切换其他已配置刮削源"), isOn: $draft.enableMultiSourceFallback)
            }

            switch draft.provider {
            case .libretroThumbnails:
                Section(CartridgeBayL10n.tr("settings.scraper.libretroSection", "Libretro 官方图库（免配置）")) {
                    Label(
                        CartridgeBayL10n.tr("settings.scraper.libretroReady", "无需注册账号或填写任何 API Key，开箱即用！"),
                        systemImage: "checkmark.seal.fill"
                    )
                    .font(.callout)
                    .foregroundStyle(.green)
                    Text(CartridgeBayL10n.tr("settings.scraper.libretroHelp", "直接从 RetroArch 官方开源图库（thumbnails.libretro.com）匹配下载盒绘封面、游戏截图与标题画面，覆盖主流复古机种。如需中文简介与评分，可随时切换至 IGDB 或 ScreenScraper。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

            case .steamGridDB:
                Section(CartridgeBayL10n.tr("settings.scraper.sgdbSection", "SteamGridDB API 凭据")) {
                    SecureField("API Key", text: $draft.steamGridDBAPIKey)
                    Text(CartridgeBayL10n.tr("settings.scraper.sgdbHelp", "支持 Steam 一键登录免费获取 API Key，提供高清竖版封面（Grid）、横幅背景（Hero）与 Logo，适合全平台封面美化。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button {
                        if let url = URL(string: "https://www.steamgriddb.com/profile/preferences/api") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label(CartridgeBayL10n.tr("settings.scraper.openSteamGridDB", "打开 SteamGridDB API 申请页"), systemImage: "arrow.up.right.square")
                    }
                    .controlSize(.small)
                }

            case .igdb:
                Section(CartridgeBayL10n.tr("settings.scraper.igdbSection", "IGDB (Twitch) API 凭据")) {
                    TextField("Client ID", text: $draft.igdbClientID)
                    SecureField("Client Secret", text: $draft.igdbClientSecret)
                    Text(CartridgeBayL10n.tr("settings.scraper.igdbHelp", "在 Twitch 开发者控制台注册免费应用（Category 选 Application Integration）即可获得 Client ID 与 Client Secret。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            if let url = URL(string: "https://dev.twitch.tv/console/apps") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("settings.scraper.openTwitchConsole", "打开 Twitch 开发者控制台"), systemImage: "arrow.up.right.square")
                        }
                        .controlSize(.small)

                        Button {
                            if let url = URL(string: "https://api-docs.igdb.com/#account-creation") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("settings.scraper.openIGDBDocs", "IGDB 申请教程"), systemImage: "book")
                        }
                        .controlSize(.small)
                    }
                }

            case .screenScraper:
                Section(CartridgeBayL10n.tr("settings.scraper.ssSection", "ScreenScraper API 凭据")) {
                    TextField("Dev ID", text: $draft.screenScraperDevID)
                    SecureField("Dev Password", text: $draft.screenScraperDevPassword)
                    TextField(CartridgeBayL10n.tr("settings.scraper.ssUser", "用户名（可选，提升配额）"), text: $draft.screenScraperUsername)
                    SecureField(CartridgeBayL10n.tr("settings.scraper.ssPass", "密码（可选）"), text: $draft.screenScraperPassword)
                    Text(CartridgeBayL10n.tr("settings.scraper.ssHelp", "支持按文件 CRC32 精确匹配并抓取多语言名称与简介。需在 ScreenScraper 官网注册账号并申请开发者 API 凭据。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button {
                            if let url = URL(string: "https://www.screenscraper.fr/") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("settings.scraper.openScreenScraper", "打开 ScreenScraper 官网"), systemImage: "arrow.up.right.square")
                        }
                        .controlSize(.small)

                        Button {
                            if let url = URL(string: "https://www.screenscraper.fr/webapi2.php") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("settings.scraper.openScreenScraperAPI", "开发者 API 说明"), systemImage: "book")
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section {
                HStack {
                    Text(
                        draft.hasActiveCredentials
                            ? CartridgeBayL10n.tr("settings.scraper.credsReady", "凭据已填写")
                            : CartridgeBayL10n.tr("settings.scraper.credsMissing", "尚未填写当前来源的 API 凭据")
                    )
                        .font(.caption)
                        .foregroundStyle(draft.hasActiveCredentials ? .green : .secondary)
                    Spacer()
                    Button(CartridgeBayL10n.tr("settings.scraper.save", "保存设置")) {
                        viewModel.saveScraperConfig(draft)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }
}
