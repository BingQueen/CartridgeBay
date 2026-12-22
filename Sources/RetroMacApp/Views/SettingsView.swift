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
        }
        .frame(width: 600, height: 420)
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        Form {
            Section("ES-DE 数据源路径（留空则自动读取）") {
                pathRow(
                    title: "ES-DE 数据目录",
                    placeholder: "~/ES-DE",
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
                    placeholder: "/Applications/ES-DE.app",
                    effectivePath: viewModel.paths.esdeAppURL.path,
                    text: $viewModel.esdeAppPathOverride,
                    chooseDirectories: false,
                    allowAppsOnly: true
                )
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
            panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
            panel.treatsFilePackagesAsDirectories = false
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
}

private struct EmulatorsSettingsTab: View {
    @Bindable var viewModel: LibraryViewModel

    private let builder = LaunchCommandBuilder()

    var body: some View {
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
