import AppKit
import CartridgeBayCore
import SwiftUI
import UniformTypeIdentifiers

struct EmulatorManagerSheet: View {
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    private enum ManagerTab: String, CaseIterable, Identifiable {
        case installers
        case presets
        case coresAndBIOS

        var id: String { rawValue }

        var title: String {
            switch self {
            case .installers:
                return CartridgeBayL10n.tr("emulator.tab.installers", "安装与更新")
            case .presets:
                return CartridgeBayL10n.tr("emulator.tab.presets", "画质与手柄预设")
            case .coresAndBIOS:
                return CartridgeBayL10n.tr("emulator.tab.coresAndBIOS", "核心与 BIOS")
            }
        }
    }

    @State private var selectedTab: ManagerTab = .installers
    @State private var draftProfile: EmulatorPresetProfile
    @State private var selectedEmulatorIDs: Set<String>
    @State private var isBIOSDropTargeted: Bool = false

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
        let _ = viewModel.localizationRevision

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(CartridgeBayL10n.tr("emulator.managerTitle", "模拟器与配置中心"))
                        .font(.title3.weight(.bold))
                    Text(CartridgeBayL10n.tr("emulator.managerSubtitle", "一键检测/更新常用 macOS 独立模拟器，并安全同步全屏、分辨率与手柄预设。"))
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
                .frame(width: 340)
            }
            .padding(18)

            Divider()

            Group {
                switch selectedTab {
                case .installers:
                    installersTab
                case .presets:
                    presetsTab
                case .coresAndBIOS:
                    coresAndBIOSTab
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
                Button(CartridgeBayL10n.tr("common.done", "完成")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 820, height: 580)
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
            HStack(spacing: 10) {
                Text(CartridgeBayL10n.fmt("emulator.installTarget", "安装目标：%@", viewModel.effectiveEmulatorsInstallDirectory.path))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if viewModel.isBatchInstallingEmulators {
                    Button(CartridgeBayL10n.tr("emulator.stopBatch", "停止安装")) {
                        viewModel.cancelBatchEmulatorInstall()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        viewModel.installAllMissingEmulators()
                    } label: {
                        Label(CartridgeBayL10n.tr("emulator.installAll", "一键安装全部"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.installingEmulatorID != nil || viewModel.isCheckingEmulatorUpdates)
                }
                Button {
                    Task {
                        await viewModel.checkEmulatorUpdates()
                    }
                } label: {
                    if viewModel.isCheckingEmulatorUpdates {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text(CartridgeBayL10n.tr("emulator.checking", "正在检查…"))
                        }
                    } else {
                        Label(CartridgeBayL10n.tr("emulator.checkUpdates", "检查更新"), systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(viewModel.isCheckingEmulatorUpdates || viewModel.isBatchInstallingEmulators)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)

            if let progressText = viewModel.batchInstallProgressText {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(progressText)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.1))
            }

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
                Text(status.descriptor.localizedSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = status.checkError {
                    Text(CartridgeBayL10n.fmt("emulator.checkFailed", "检查失败：%@", error))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                NSWorkspace.shared.open(status.descriptor.preferredDownloadPageURL)
            } label: {
                Image(systemName: "arrow.up.right.square")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(CartridgeBayL10n.fmt("emulator.openDownloadPageHelp", "在浏览器打开 %@ 官方下载页", status.descriptor.displayName))

            if status.installedAppURL != nil {
                Button {
                    viewModel.openEmulatorInFinder(status)
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(CartridgeBayL10n.tr("common.revealInFinder", "在 Finder 中显示"))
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
            Text(CartridgeBayL10n.fmt("emulator.installedVersion", "已装 %@", local))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        } else if status.installedAppURL != nil {
            Text(CartridgeBayL10n.tr("emulator.installed", "已安装"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        }

        if let latest = status.latestVersion {
            Text(CartridgeBayL10n.fmt("emulator.latestVersion", "最新 %@", latest))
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
                Text(CartridgeBayL10n.tr("emulator.installing", "安装中…"))
                    .font(.caption)
            }
            .frame(width: 96)
        } else if status.directDownloadURL != nil || status.descriptor.supportsAutomatedInstall {
            let label: String = {
                switch status.updateState {
                case .notInstalled: return CartridgeBayL10n.tr("emulator.action.install", "一键安装")
                case .updateAvailable: return CartridgeBayL10n.tr("emulator.action.update", "一键更新")
                default: return CartridgeBayL10n.tr("emulator.action.reinstall", "重新安装")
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
            Button(CartridgeBayL10n.tr("emulator.action.website", "前往官网")) {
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
                Section(CartridgeBayL10n.tr("preset.sectionDisplay", "显示与画质")) {
                    Toggle(CartridgeBayL10n.tr("preset.fullscreen", "启动时自动全屏"), isOn: $draftProfile.launchFullscreen)
                    Picker(CartridgeBayL10n.tr("preset.aspectRatio", "画面比例"), selection: $draftProfile.aspectRatio) {
                        ForEach(AspectRatioPreset.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    Picker(CartridgeBayL10n.tr("preset.resolutionScale", "3D 渲染倍率"), selection: $draftProfile.internalResolutionScale) {
                        ForEach(ResolutionScalePreset.allCases) { scale in
                            Text(scale.title).tag(scale)
                        }
                    }
                    Toggle(CartridgeBayL10n.tr("preset.integerScaling", "整数缩放（2D 像素更锐利）"), isOn: $draftProfile.integerScaling)
                    Toggle(CartridgeBayL10n.tr("preset.vsync", "垂直同步 (VSync)"), isOn: $draftProfile.vsyncEnabled)
                }

                Section(CartridgeBayL10n.tr("preset.sectionInput", "输入")) {
                    Toggle(CartridgeBayL10n.tr("preset.controllerAuto", "启用手柄自动映射 (SDL2)"), isOn: $draftProfile.controllerAutoConfig)
                }

                Section(CartridgeBayL10n.tr("preset.sectionTargets", "目标模拟器")) {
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
                    Text(CartridgeBayL10n.tr("preset.previewHeader", "将写入以下配置文件（首次自动备份为 .cartridgebay.bak）"))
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
                        Text(CartridgeBayL10n.tr("preset.emptyTargets", "请在左侧至少勾选一个目标模拟器。"))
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
                                        Text(CartridgeBayL10n.tr("preset.hasBackup", "已有备份"))
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Color.green.opacity(0.14), in: Capsule())
                                    } else {
                                        Text(
                                            plan.fileExists
                                                ? CartridgeBayL10n.tr("preset.willBackup", "将自动备份")
                                                : CartridgeBayL10n.tr("preset.willCreate", "将新建")
                                        )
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
                    Button(CartridgeBayL10n.tr("preset.restoreBackup", "恢复备份")) {
                        viewModel.restoreEmulatorBackups(for: Array(selectedEmulatorIDs))
                    }
                    .disabled(!hasAnyBackup)

                    Spacer()

                    Button(CartridgeBayL10n.tr("preset.syncButton", "一键同步配置")) {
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

    // MARK: - Cores & BIOS Tab

    private var coresAndBIOSTab: some View {
        let _ = viewModel.biosAuditRevision
        let biosResults = viewModel.inspectBIOSStatuses()
        let coreResults = viewModel.inspectRetroArchCoreStatuses()
        let biosReadyCount = biosResults.filter(\.isPresent).count
        let coresInstalledCount = coreResults.filter(\.isInstalled).count

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(
                    CartridgeBayL10n.fmt(
                        "bios.summary",
                        "BIOS：%d/%d 已就绪 · RetroArch 核心：%d/%d 已安装",
                        biosReadyCount,
                        biosResults.count,
                        coresInstalledCount,
                        coreResults.count
                    )
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    viewModel.presentPackageInstallPicker()
                } label: {
                    Label(CartridgeBayL10n.tr("package.installButton", "安装 DLC / CIA…"), systemImage: "shippingbox")
                }
                .controlSize(.small)

                Button {
                    let urls = pickBIOSFiles(title: CartridgeBayL10n.tr("bios.pickTitle", "选择要自动归位的 BIOS 文件"))
                    viewModel.importBIOSFiles(urls, into: nil)
                } label: {
                    Label(CartridgeBayL10n.tr("bios.smartImport", "智能导入 BIOS…"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    viewModel.biosAuditRevision += 1
                    viewModel.statusMessage = CartridgeBayL10n.tr("status.biosRescanned", "已重新检测 BIOS 与核心状态")
                } label: {
                    Label(CartridgeBayL10n.tr("bios.rescan", "重新检测"), systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)

            if let coreProgress = viewModel.batchCoreDownloadProgressText {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(coreProgress)
                        .font(.caption)
                    Spacer()
                    Button(CartridgeBayL10n.tr("bios.core.stopBatch", "停止")) {
                        viewModel.cancelBatchCoreDownload()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.1))
            }

            Divider()

            ZStack {
                List {
                    Section {
                        ForEach(biosResults) { result in
                            biosRow(result)
                        }
                    } header: {
                        Text(CartridgeBayL10n.tr("bios.sectionBIOS", "BIOS / 固件体检（支持直接拖入 BIOS 文件自动归位）"))
                    } footer: {
                        Text(CartridgeBayL10n.tr("bios.legalNote", "CartridgeBay 不内置也不提供任何版权 BIOS 文件下载，仅检测本地目录并复制你自行提供的文件。"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Section {
                        if coreResults.isEmpty {
                            Text(CartridgeBayL10n.tr("bios.core.empty", "当前机种配置中未发现 RetroArch 核心引用。"))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(coreResults) { core in
                                coreRow(core)
                            }
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Text(CartridgeBayL10n.tr("bios.sectionCores", "RetroArch 核心状态"))
                            Spacer()
                            if viewModel.isBatchDownloadingCores {
                                Button(CartridgeBayL10n.tr("bios.core.stopBatch", "停止下载")) {
                                    viewModel.cancelBatchCoreDownload()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            } else {
                                let hasMissingCores = coreResults.contains { !$0.isInstalled }
                                let hasInstalledCores = coreResults.contains(where: \.isInstalled)
                                Button(CartridgeBayL10n.tr("bios.core.downloadAll", "一键下载缺失核心")) {
                                    viewModel.downloadAllMissingRetroArchCores()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                                .disabled(!hasMissingCores || viewModel.downloadingCoreFilename != nil)

                                Button(CartridgeBayL10n.tr("bios.core.updateAll", "更新已装核心")) {
                                    viewModel.updateAllInstalledRetroArchCores()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .disabled(!hasInstalledCores || viewModel.downloadingCoreFilename != nil)
                            }
                            Button(CartridgeBayL10n.tr("bios.openCoresFolder", "打开核心目录")) {
                                viewModel.openRetroArchCoresFolder()
                            }
                            .controlSize(.mini)
                            Button(CartridgeBayL10n.tr("bios.openRetroArch", "启动 RetroArch")) {
                                viewModel.launchRetroArchApp()
                            }
                            .controlSize(.mini)
                        }
                    }
                }

                if isBIOSDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6]))
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            VStack(spacing: 6) {
                                Image(systemName: "arrow.down.doc.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(Color.accentColor)
                                Text(CartridgeBayL10n.tr("bios.dropHint", "松开以自动匹配并复制 BIOS 文件到对应目录"))
                                    .font(.callout.weight(.semibold))
                            }
                        }
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isBIOSDropTargeted) { providers in
                handleBIOSDrop(providers: providers)
            }
        }
    }

    private func biosRow(_ result: BIOSCheckResult) -> some View {
        let iconName: String
        let iconColor: Color
        if result.isPresent {
            iconName = "checkmark.circle.fill"
            iconColor = .green
        } else if result.requirement.isRequired {
            iconName = "exclamationmark.triangle.fill"
            iconColor = .orange
        } else {
            iconName = "circle.dashed"
            iconColor = .secondary
        }

        return HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.title3)
                .foregroundStyle(iconColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("\(result.requirement.emulatorName) · \(result.requirement.localizedTitle)")
                        .font(.callout.weight(.semibold))
                    Text(
                        result.requirement.isRequired
                            ? CartridgeBayL10n.tr("bios.badge.required", "必需")
                            : CartridgeBayL10n.tr("bios.badge.optional", "可选")
                    )
                    .font(.caption2)
                    .foregroundStyle(result.requirement.isRequired ? .orange : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background((result.requirement.isRequired ? Color.orange : Color.gray).opacity(0.14), in: Capsule())
                }

                if let matched = result.matchedFileURL {
                    Text(CartridgeBayL10n.fmt("bios.status.present", "已就绪：%@", matched.lastPathComponent))
                        .font(.caption.monospaced())
                        .foregroundStyle(.green)
                } else {
                    Text(CartridgeBayL10n.fmt("bios.status.missing", "期望文件：%@", result.requirement.acceptedFilenames.joined(separator: " / ")))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text(result.targetDirectoryURL.path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if let officialURL = result.requirement.officialDownloadPageURL {
                Button {
                    NSWorkspace.shared.open(officialURL)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(CartridgeBayL10n.tr("bios.openOfficialPage", "前往官网获取系统固件"))
            }

            Button(CartridgeBayL10n.tr("bios.importForTarget", "导入…")) {
                let title = CartridgeBayL10n.fmt("bios.pickTargetTitle", "选择要复制到 %@ 的 BIOS 文件", result.requirement.emulatorName)
                let urls = pickBIOSFiles(title: title)
                viewModel.importBIOSFiles(urls, into: result.requirement)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                viewModel.openBIOSLocation(result)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(CartridgeBayL10n.tr("bios.openFolder", "打开 BIOS 目录"))
        }
        .padding(.vertical, 4)
    }

    private func coreRow(_ core: RetroArchCoreCheckResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: core.isInstalled ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.title3)
                .foregroundStyle(core.isInstalled ? .green : .orange)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(core.displayName)
                        .font(.callout.weight(.medium))
                    Text(core.coreFilename)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                Text(core.systemNames.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            if core.isInstalled {
                Button {
                    Task {
                        await viewModel.downloadRetroArchCore(core.coreFilename)
                    }
                } label: {
                    if viewModel.downloadingCoreFilename == core.coreFilename {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(CartridgeBayL10n.tr("bios.core.update", "更新"))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.downloadingCoreFilename != nil || viewModel.isBatchDownloadingCores)
            } else {
                Button {
                    Task {
                        await viewModel.downloadRetroArchCore(core.coreFilename)
                    }
                } label: {
                    if viewModel.downloadingCoreFilename == core.coreFilename {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(CartridgeBayL10n.tr("bios.core.download", "下载核心"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.downloadingCoreFilename != nil || viewModel.isBatchDownloadingCores)
            }

            Text(
                core.isInstalled
                    ? CartridgeBayL10n.tr("bios.core.installed", "已安装")
                    : CartridgeBayL10n.tr("bios.core.missing", "未安装")
            )
            .font(.caption)
            .foregroundStyle(core.isInstalled ? .green : .orange)
        }
        .padding(.vertical, 2)
    }

    private func pickBIOSFiles(title: String) -> [URL] {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        return panel.runModal() == .OK ? panel.urls : []
    }

    private func handleBIOSDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }

        let lock = NSLock()
        var collectedURLs: [URL] = []
        let group = DispatchGroup()

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                if let resolvedURL {
                    lock.lock()
                    collectedURLs.append(resolvedURL)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            lock.lock()
            let urlsToImport = collectedURLs
            lock.unlock()
            Task { @MainActor in
                viewModel.importBIOSFiles(urlsToImport, into: nil)
            }
        }
        return true
    }
}
