import AppKit
import RetroMacCore
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        TabView {
            GeneralSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label("路径与 ES-DE", systemImage: "folder.badge.gearshape")
                }

            EmulatorsSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label("模拟器检测", systemImage: "cpu")
                }

            ScraperSettingsTab(viewModel: viewModel)
                .tabItem {
                    Label("刮削器", systemImage: "sparkles")
                }
        }
        .frame(width: 620, height: 480)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        Form {
            Section("ES-DE 数据源路径（留空则自动读取）") {
                pathRow(
                    title: "ES-DE 数据目录",
                    placeholder: "~/ES-DE", // NOSONAR
                    effectivePath: viewModel.paths.esdeDataDirectory.path,
                    text: $viewModel.esdeDataPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: "ROM 目录",
                    placeholder: "自动从 es_settings.xml 读取",
                    effectivePath: viewModel.paths.romsDirectory.path,
                    text: $viewModel.romsPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: "媒体封面目录",
                    placeholder: "自动从 es_settings.xml 读取",
                    effectivePath: viewModel.paths.mediaDirectory.path,
                    text: $viewModel.mediaPathOverride,
                    chooseDirectories: true
                )
                pathRow(
                    title: "ES-DE 应用",
                    placeholder: "/Applications/ES-DE.app", // NOSONAR
                    effectivePath: viewModel.paths.esdeAppURL.path,
                    text: $viewModel.esdeAppPathOverride,
                    chooseDirectories: false,
                    allowAppsOnly: true
                )
            }

            Section("应用更新") {
                Toggle("启动时自动检查 RetroMac 更新", isOn: $viewModel.autoCheckAppUpdates)
                HStack {
                    Text("当前版本：\(viewModel.currentAppVersion)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(viewModel.isCheckingAppUpdate ? "检查中…" : "立即检查更新") {
                        Task {
                            await viewModel.checkForAppUpdates(userInitiated: true)
                        }
                    }
                    .disabled(viewModel.isCheckingAppUpdate)
                }
            }

            Section {
                HStack {
                    Button("恢复自动检测") {
                        viewModel.resetPathOverrides()
                    }
                    Spacer()
                    Button("立即重新扫描") {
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
                Button("选择…") {
                    if let chosen = pickPath(
                        chooseDirectories: chooseDirectories,
                        allowAppsOnly: allowAppsOnly
                    ) {
                        text.wrappedValue = chosen.path
                    }
                }
            }
            Text("当前生效：\(effectivePath)")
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
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true) // NOSONAR
            panel.treatsFilePackagesAsDirectories = false
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

private struct EmulatorsSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    private let builder = LaunchCommandBuilder()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("管理已安装模拟器、检查更新或一键同步画质/手柄预设")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("打开模拟器与配置中心…") {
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
                    Text("尚未加载机种配置，请先返回主界面刷新媒体库。")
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
                                        Text(command.label)
                                            .font(.callout.weight(.medium))
                                        Text(command.template)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(available ? "已检测到" : "未安装")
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
        Form {
            Section("通用设置") {
                Picker("元数据来源", selection: $draft.provider) {
                    ForEach(ScraperProviderKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                Picker("语言偏好", selection: $draft.languagePreference) {
                    ForEach(ScraperLanguagePreference.allCases) { pref in
                        Text(pref.title).tag(pref)
                    }
                }
                Toggle("覆盖已有封面与截图", isOn: $draft.overwriteExistingMedia)
                Toggle("覆盖已有游戏名与简介", isOn: $draft.overwriteExistingMetadata)
            }

            if draft.provider == .igdb {
                Section("IGDB (Twitch) API 凭据") {
                    TextField("Client ID", text: $draft.igdbClientID)
                    SecureField("Client Secret", text: $draft.igdbClientSecret)
                    Text("在 dev.twitch.tv 注册免费应用即可获得 Client ID 与 Secret。刮削结果按 ES-DE 规范保存。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("ScreenScraper API 凭据") {
                    TextField("Dev ID", text: $draft.screenScraperDevID)
                    SecureField("Dev Password", text: $draft.screenScraperDevPassword)
                    TextField("用户名（可选，提升配额）", text: $draft.screenScraperUsername)
                    SecureField("密码（可选）", text: $draft.screenScraperPassword)
                    Text("支持按文件 CRC/MD5/SHA1 精确匹配，并可优先抓取中文名称与简介。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    Text(draft.hasActiveCredentials ? "凭据已填写" : "尚未填写当前来源的 API 凭据")
                        .font(.caption)
                        .foregroundStyle(draft.hasActiveCredentials ? .green : .secondary)
                    Spacer()
                    Button("保存设置") {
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
