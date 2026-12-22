import AppKit
import RetroMacCore
import SwiftUI

struct EmulatorManagerSheet: View {
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    private enum ManagerTab: String, CaseIterable, Identifiable {
        case installers
        case presets

        var id: String { rawValue }

        var title: String {
            switch self {
            case .installers:
                return "安装与更新"
            case .presets:
                return "画质与手柄预设"
            }
        }
    }

    @State private var selectedTab: ManagerTab = .installers
    @State private var draftProfile: EmulatorPresetProfile
    @State private var selectedEmulatorIDs: Set<String>

    init(viewModel: LibraryViewModel) {
        self.viewModel = viewModel
        _draftProfile = State(initialValue: viewModel.emulatorPresetProfile)

        let installedSupported = viewModel.emulatorStatuses
            .filter { $0.descriptor.supportsConfigSync && $0.installedAppURL != nil }
            .map(\.id)
        if installedSupported.isEmpty {
            _selectedEmulatorIDs = State(initialValue: Set(EmulatorConfigSyncService.supportedEmulatorIDs))
        } else {
            _selectedEmulatorIDs = State(initialValue: Set(installedSupported))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("模拟器与配置中心")
                        .font(.title3.weight(.bold))
                    Text("一键检测/更新常用 macOS 独立模拟器，并安全同步全屏、分辨率与手柄预设。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $selectedTab) {
                    ForEach(ManagerTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
            .padding(18)

            Divider()

            Group {
                switch selectedTab {
                case .installers:
                    installersTab
                case .presets:
                    presetsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                if let msg = viewModel.statusMessage, !msg.isEmpty {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 760, height: 560)
        .task {
            if viewModel.emulatorStatuses.isEmpty {
                viewModel.refreshLocalEmulatorStatuses()
                let installedSupported = viewModel.emulatorStatuses
                    .filter { $0.descriptor.supportsConfigSync && $0.installedAppURL != nil }
                    .map(\.id)
                if !installedSupported.isEmpty {
                    selectedEmulatorIDs = Set(installedSupported)
                }
            }
        }
    }

    // MARK: - Installers Tab

    private var installersTab: some View {
        VStack(spacing: 0) {
            HStack {
                Text("安装目标：\(FileManager.default.isWritableFile(atPath: "/Applications") ? "/Applications" : "~/Applications")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task {
                        await viewModel.checkEmulatorUpdates()
                    }
                } label: {
                    if viewModel.isCheckingEmulatorUpdates {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在检查…")
                        }
                    } else {
                        Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(viewModel.isCheckingEmulatorUpdates)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            List {
                ForEach(viewModel.emulatorStatuses) { status in
                    emulatorRow(status)
                }
            }
        }
    }

    private func emulatorRow(_ status: EmulatorStatus) -> some View {
        HStack(spacing: 12) {
            statusIcon(status.updateState)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(status.descriptor.displayName)
                        .font(.callout.weight(.semibold))
                    versionPill(status)
                }
                Text(status.descriptor.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = status.checkError {
                    Text("检查失败：\(error)")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }

            Spacer()

            if status.installedAppURL != nil {
                Button {
                    viewModel.openEmulatorInFinder(status)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("在 Finder 中显示")
            }

            primaryActionButton(for: status)
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func statusIcon(_ state: EmulatorUpdateState) -> some View {
        switch state {
        case .notInstalled:
            Image(systemName: "arrow.down.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
        case .upToDate:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)
        case .updateAvailable:
            Image(systemName: "arrow.up.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
        case .installedUnknownRemote:
            Image(systemName: "checkmark.circle")
                .font(.title3)
                .foregroundStyle(.teal)
        }
    }

    @ViewBuilder
    private func versionPill(_ status: EmulatorStatus) -> some View {
        if let local = status.installedVersion {
            Text("已装 \(local)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        } else if status.installedAppURL != nil {
            Text("已安装")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        }

        if let latest = status.latestVersion {
            Text("最新 \(latest)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(status.updateState == .updateAvailable ? Color.accentColor : .secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(
                    status.updateState == .updateAvailable
                        ? Color.accentColor.opacity(0.14)
                        : Color.gray.opacity(0.12),
                    in: Capsule()
                )
        }
    }

    @ViewBuilder
    private func primaryActionButton(for status: EmulatorStatus) -> some View {
        if viewModel.installingEmulatorID == status.id {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("安装中…")
                    .font(.caption)
            }
            .frame(width: 96)
        } else if status.directDownloadURL != nil {
            let label: String = {
                switch status.updateState {
                case .notInstalled: return "一键安装"
                case .updateAvailable: return "一键更新"
                default: return "重新安装"
                }
            }()
            Button(label) {
                Task {
                    await viewModel.installOrUpdateEmulator(status)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(viewModel.installingEmulatorID != nil)
        } else {
            Button("前往官网") {
                NSWorkspace.shared.open(status.releasePageURL)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Presets Tab

    private var presetsTab: some View {
        let _ = viewModel.configSyncRevision
        let plans = viewModel.buildConfigSyncPlans(
            profile: draftProfile,
            emulatorIDs: Array(selectedEmulatorIDs)
        )
        let hasAnyBackup = plans.contains(where: \.hasBackup)

        return HStack(spacing: 0) {
            Form {
                Section("显示与画质") {
                    Toggle("启动时自动全屏", isOn: $draftProfile.launchFullscreen)
                    Picker("画面比例", selection: $draftProfile.aspectRatio) {
                        ForEach(AspectRatioPreset.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    Picker("3D 渲染倍率", selection: $draftProfile.internalResolutionScale) {
                        ForEach(ResolutionScalePreset.allCases) { scale in
                            Text(scale.title).tag(scale)
                        }
                    }
                    Toggle("整数缩放（2D 像素更锐利）", isOn: $draftProfile.integerScaling)
                    Toggle("垂直同步 (VSync)", isOn: $draftProfile.vsyncEnabled)
                }

                Section("输入") {
                    Toggle("启用手柄自动映射 (SDL2)", isOn: $draftProfile.controllerAutoConfig)
                }

                Section("目标模拟器") {
                    ForEach(EmulatorCatalog.all.filter(\.supportsConfigSync)) { descriptor in
                        let isSelected = selectedEmulatorIDs.contains(descriptor.id)
                        Toggle(descriptor.displayName, isOn: Binding(
                            get: { isSelected },
                            set: { enabled in
                                if enabled {
                                    selectedEmulatorIDs.insert(descriptor.id)
                                } else {
                                    selectedEmulatorIDs.remove(descriptor.id)
                                }
                            }
                        ))
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 330)

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("将写入以下配置文件（首次自动备份为 .retromac.bak）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)

                Divider()

                List {
                    if plans.isEmpty {
                        Text("请在左侧至少勾选一个目标模拟器。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(plans) { plan in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(plan.emulatorName) — \(plan.fileURL.lastPathComponent)")
                                        .font(.callout.weight(.medium))
                                    Spacer()
                                    if plan.hasBackup {
                                        Text("已有备份")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.green.opacity(0.14), in: Capsule())
                                    } else {
                                        Text(plan.fileExists ? "将自动备份" : "将新建")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(.quaternary, in: Capsule())
                                    }
                                }
                                Text(plan.fileURL.path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                ForEach(plan.summaryItems, id: \.self) { line in
                                    Text("• \(line)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Divider()

                HStack {
                    Button("恢复备份") {
                        viewModel.restoreEmulatorBackups(for: Array(selectedEmulatorIDs))
                    }
                    .disabled(!hasAnyBackup)

                    Spacer()

                    Button("一键同步配置") {
                        viewModel.applyEmulatorPresets(
                            profile: draftProfile,
                            emulatorIDs: Array(selectedEmulatorIDs)
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedEmulatorIDs.isEmpty)
                }
                .padding(12)
            }
        }
    }
}
