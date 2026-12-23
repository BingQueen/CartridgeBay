import AppKit
import CartridgeBayCore
import SwiftUI

struct SetupWizardSheet: View {
    @Bindable var viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    private enum Step: Int, CaseIterable {
        case mode = 0
        case directories = 1
        case apps = 2
        case extras = 3
        case graphics = 4

        var title: String {
            switch self {
            case .mode:
                return CartridgeBayL10n.tr("wizard.step.mode", "1. 运行模式")
            case .directories:
                return CartridgeBayL10n.tr("wizard.step.directories", "2. 目录配置")
            case .apps:
                return CartridgeBayL10n.tr("wizard.step.apps", "3. 模拟器安装")
            case .extras:
                return CartridgeBayL10n.tr("wizard.step.extras", "4. 核心与刮削器")
            case .graphics:
                return CartridgeBayL10n.tr("wizard.step.graphics", "5. 画质预设")
            }
        }
    }

    @State private var currentStep: Step = .mode
    @State private var selectedMode: StorageMode
    @State private var portableRoot: String
    @State private var romsOverride: String
    @State private var biosOverride: String
    @State private var emulatorsOverride: String
    @State private var esdeDataOverride: String
    @State private var esdeAppOverride: String
    @State private var showAdvancedPortableOverrides: Bool = false
    @State private var wizardInstallingID: String?
    @State private var wizardInstallMessage: String?
    @State private var wizardInstallError: String?
    @State private var wizardFailedDescriptors: [ManagedEmulatorDescriptor] = []
    @State private var wizardRefreshTick: Int = 0
    @State private var showAllWizardEmulators: Bool = false
    @State private var wizardInstallTask: Task<Void, Never>?
    @State private var scraperDraft: ScraperConfiguration
    @State private var graphicsDraft: EmulatorPresetProfile
    @State private var applyGraphicsOnFinish: Bool = true

    init(viewModel: LibraryViewModel) {
        self.viewModel = viewModel
        _selectedMode = State(initialValue: viewModel.storageMode)
        _portableRoot = State(initialValue: viewModel.portableRootPath)
        _romsOverride = State(initialValue: viewModel.romsPathOverride)
        _biosOverride = State(initialValue: viewModel.biosPathOverride)
        _emulatorsOverride = State(initialValue: viewModel.emulatorsPathOverride)
        _esdeDataOverride = State(initialValue: viewModel.esdeDataPathOverride)
        _esdeAppOverride = State(initialValue: viewModel.esdeAppPathOverride)
        _scraperDraft = State(initialValue: viewModel.scraperConfig)
        _graphicsDraft = State(initialValue: viewModel.emulatorPresetProfile)
    }

    private var portableLayout: PortableWorkspaceLayout {
        let trimmed = portableRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        let rootURL = trimmed.isEmpty
            ? PortableWorkspaceLayout.defaultRootDirectory()
            : ESDEPaths.expandTilde(in: trimmed)
        return PortableWorkspaceLayout(rootDirectory: rootURL)
    }

    private var effectiveEmulatorsURL: URL {
        let trimmed = emulatorsOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return ESDEPaths.expandTilde(in: trimmed)
        }
        if selectedMode == .portable {
            return portableLayout.emulatorsDirectory
        }
        return URL(fileURLWithPath: "/Applications", isDirectory: true)
    }

    private var effectiveESDEAppURL: URL {
        let trimmed = esdeAppOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        let overrideURL = trimmed.isEmpty ? nil : ESDEPaths.expandTilde(in: trimmed)
        return ESDEPaths.resolveESDEAppURL(
            override: overrideURL,
            bundledAppsDirectory: BundledAppsLocator.defaultDirectory,
            emulatorsDirectory: selectedMode == .portable ? effectiveEmulatorsURL : nil
        )
    }

    private var isEffectiveESDEBundled: Bool {
        BundledAppsLocator.isBundledApp(effectiveESDEAppURL, in: BundledAppsLocator.defaultDirectory)
    }

    private var isEffectiveESDEInstalled: Bool {
        FileManager.default.fileExists(atPath: effectiveESDEAppURL.path)
    }

    private var wizardSearchDirectories: [URL] {
        var dirs: [URL] = []
        if let bundled = BundledAppsLocator.defaultDirectory {
            dirs.append(bundled)
        }
        if selectedMode == .portable || !emulatorsOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dirs.append(effectiveEmulatorsURL)
        }
        dirs.append(contentsOf: FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask))
        dirs.append(contentsOf: FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask))
        var unique: [URL] = []
        var seen: Set<String> = []
        for dir in dirs {
            let p = dir.standardizedFileURL.path
            if seen.insert(p).inserted {
                unique.append(dir.standardizedFileURL)
            }
        }
        return unique
    }

    var body: some View {
        let _ = viewModel.localizationRevision

        VStack(spacing: 0) {
            headerBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch currentStep {
                    case .mode:
                        modeStepView
                    case .directories:
                        directoriesStepView
                    case .apps:
                        appsStepView
                    case .extras:
                        extrasStepView
                    case .graphics:
                        graphicsStepView
                    }
                }
                .padding(24)
            }

            Divider()
            footerBar
        }
        .frame(width: 720, height: 580)
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CartridgeBayL10n.tr("wizard.title", "欢迎使用 CartridgeBay"))
                        .font(.title2.bold())
                    Text(CartridgeBayL10n.tr("wizard.subtitle", "快速配置工作模式、模拟器和 BIOS 目录，开箱即用"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.rawValue) { step in
                    let isActive = step == currentStep
                    let isPassed = step.rawValue < currentStep.rawValue
                    Button {
                        currentStep = step
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: stepIconName(isActive: isActive, isPassed: isPassed))
                                .font(.caption)
                            Text(step.title)
                                .font(.caption.weight(isActive ? .semibold : .regular))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isActive ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.08))
                        .foregroundStyle(stepForegroundColor(isActive: isActive, isPassed: isPassed))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.bar)
    }

    private func stepIconName(isActive: Bool, isPassed: Bool) -> String {
        if isPassed { return "checkmark.circle.fill" }
        if isActive { return "circle.inset.filled" }
        return "circle"
    }

    private func stepForegroundColor(isActive: Bool, isPassed: Bool) -> Color {
        if isActive { return Color.accentColor }
        if isPassed { return .primary }
        return .secondary
    }

    private var footerBar: some View {
        HStack {
            if viewModel.hasCompletedSetup {
                Button(CartridgeBayL10n.tr("common.cancel", "取消")) {
                    viewModel.isSetupWizardPresented = false
                    dismiss()
                }
            } else {
                Button(CartridgeBayL10n.tr("wizard.useDefaults", "使用默认配置跳过")) {
                    finishSetup()
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            if currentStep.rawValue > 0 {
                Button(CartridgeBayL10n.tr("wizard.previous", "上一步")) {
                    if let prev = Step(rawValue: currentStep.rawValue - 1) {
                        currentStep = prev
                    }
                }
            }

            if currentStep != .graphics {
                Button(CartridgeBayL10n.tr("wizard.next", "下一步")) {
                    if let next = Step(rawValue: currentStep.rawValue + 1) {
                        currentStep = next
                    }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(CartridgeBayL10n.tr("wizard.finish", "完成并进入 CartridgeBay")) {
                    finishSetup()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.bar)
    }

    // MARK: - Step 1: Storage Mode

    private var modeStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(CartridgeBayL10n.tr("wizard.modeHeading", "选择 CartridgeBay 数据与模拟器组织方式"))
                .font(.headline)

            modeCard(
                mode: .portable,
                icon: "externaldrive.fill.badge.checkmark",
                title: CartridgeBayL10n.tr("wizard.modePortableTitle", "Portable 便携模式（默认推荐）"),
                badge: CartridgeBayL10n.tr("wizard.recommended", "推荐"),
                description: CartridgeBayL10n.tr(
                    "wizard.modePortableDesc",
                    "类似 RetroBat，将 ROM、BIOS、模拟器、存档与 ES-DE 配置集中在同一个根目录（默认 ~/CartridgeBay，可随时选到外置硬盘），不污染系统目录，方便备份与迁移。"
                ),
                bullets: [
                    "roms/ — 集中存放各机种游戏 ROM",
                    "bios/ — 集中存放模拟器 BIOS 文件",
                    "emulators/ — 自动下载与管理独立模拟器",
                    "es-de/ & saves/ — ES-DE 媒体库与存档"
                ]
            )

            modeCard(
                mode: .standard,
                icon: "macbook",
                title: CartridgeBayL10n.tr("wizard.modeStandardTitle", "标准系统模式"),
                badge: nil,
                description: CartridgeBayL10n.tr(
                    "wizard.modeStandardDesc",
                    "沿用 macOS 传统分散目录（~/ROMs、~/ES-DE、/Applications），适合已经深度配置好现有 ES-DE 环境的用户。"
                ),
                bullets: [
                    "~/ROMs & ~/ES-DE — 复用系统现有 ES-DE 数据源",
                    "/Applications — 复用系统已安装的模拟器"
                ]
            )
        }
    }

    private func modeCard(
        mode: StorageMode,
        icon: String,
        title: String,
        badge: String?,
        description: String,
        bullets: [String]
    ) -> some View {
        let isSelected = selectedMode == mode
        return Button {
            selectedMode = mode
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icon)
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 32)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if let badge {
                            Text(badge)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(Capsule())
                        }
                        Spacer()
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    }

                    Text(description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(bullets, id: \.self) { bullet in
                            Text("• \(bullet)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.22), lineWidth: isSelected ? 1.5 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 2: Directories

    private var directoriesStepView: some View {
        VStack(alignment: .leading, spacing: 16) {
            if selectedMode == .portable {
                Text(CartridgeBayL10n.tr("wizard.portableRootHeading", "选择 Portable 便携根目录"))
                    .font(.headline)

                directoryPickerRow(
                    title: CartridgeBayL10n.tr("wizard.portableRootLabel", "便携根目录"),
                    placeholder: PortableWorkspaceLayout.defaultRootDirectory().path,
                    text: $portableRoot,
                    helperText: CartridgeBayL10n.tr("wizard.portableRootHint", "完成后将自动创建 roms / bios / emulators / saves / es-de 子目录")
                )

                GroupBox(CartridgeBayL10n.tr("wizard.autoSubdirs", "自动规划的子目录")) {
                    VStack(alignment: .leading, spacing: 6) {
                        subdirRow("ROMs", path: romsOverride.isEmpty ? portableLayout.romsDirectory.path : romsOverride)
                        subdirRow("BIOS", path: biosOverride.isEmpty ? portableLayout.biosDirectory.path : biosOverride)
                        subdirRow(CartridgeBayL10n.tr("wizard.emulatorsLabel", "模拟器"), path: emulatorsOverride.isEmpty ? portableLayout.emulatorsDirectory.path : emulatorsOverride)
                        subdirRow(CartridgeBayL10n.tr("wizard.savesLabel", "存档"), path: portableLayout.savesDirectory.path)
                        subdirRow("ES-DE", path: esdeDataOverride.isEmpty ? portableLayout.esdeDataDirectory.path : esdeDataOverride)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }

                DisclosureGroup(
                    CartridgeBayL10n.tr("wizard.customOverrides", "单独指定模拟器 / BIOS / ROM 目录（可选）"),
                    isExpanded: $showAdvancedPortableOverrides
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        directoryPickerRow(
                            title: CartridgeBayL10n.tr("wizard.emulatorsDir", "模拟器目录"),
                            placeholder: portableLayout.emulatorsDirectory.path,
                            text: $emulatorsOverride,
                            helperText: nil
                        )
                        directoryPickerRow(
                            title: CartridgeBayL10n.tr("wizard.biosDir", "BIOS 目录"),
                            placeholder: portableLayout.biosDirectory.path,
                            text: $biosOverride,
                            helperText: nil
                        )
                        directoryPickerRow(
                            title: CartridgeBayL10n.tr("wizard.romsDir", "ROM 目录"),
                            placeholder: portableLayout.romsDirectory.path,
                            text: $romsOverride,
                            helperText: nil
                        )
                        directoryPickerRow(
                            title: CartridgeBayL10n.tr("wizard.esdeDataDir", "ES-DE 数据目录"),
                            placeholder: portableLayout.esdeDataDirectory.path,
                            text: $esdeDataOverride,
                            helperText: nil
                        )
                    }
                    .padding(.top, 8)
                }
            } else {
                Text(CartridgeBayL10n.tr("wizard.standardDirsHeading", "配置模拟器、BIOS 与 ROM 目录"))
                    .font(.headline)

                Text(CartridgeBayL10n.tr("wizard.standardDirsHint", "留空将自动使用系统默认路径（~/ROMs、~/ES-DE、/Applications）。"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                directoryPickerRow(
                    title: CartridgeBayL10n.tr("wizard.romsDir", "ROM 目录"),
                    placeholder: "~/ROMs",
                    text: $romsOverride,
                    helperText: nil
                )
                directoryPickerRow(
                    title: CartridgeBayL10n.tr("wizard.biosDir", "BIOS 目录"),
                    placeholder: CartridgeBayL10n.tr("wizard.biosAutoHint", "留空则按各模拟器默认 BIOS 目录检测"),
                    text: $biosOverride,
                    helperText: nil
                )
                directoryPickerRow(
                    title: CartridgeBayL10n.tr("wizard.emulatorsDir", "模拟器目录"),
                    placeholder: "/Applications",
                    text: $emulatorsOverride,
                    helperText: nil
                )
                directoryPickerRow(
                    title: CartridgeBayL10n.tr("wizard.esdeDataDir", "ES-DE 数据目录"),
                    placeholder: "~/ES-DE",
                    text: $esdeDataOverride,
                    helperText: nil
                )
            }
        }
    }

    private func subdirRow(_ label: String, path: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption.bold())
                .frame(width: 68, alignment: .leading)
            Text(path)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
    }

    private func directoryPickerRow(
        title: String,
        placeholder: String,
        text: Binding<String>,
        helperText: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.medium))
            HStack {
                TextField(placeholder, text: text)
                    .textFieldStyle(.roundedBorder)
                Button(CartridgeBayL10n.tr("common.choose", "选择…")) {
                    if let url = pickDirectory() {
                        text.wrappedValue = url.path
                    }
                }
                if !text.wrappedValue.isEmpty && title != CartridgeBayL10n.tr("wizard.portableRootLabel", "便携根目录") {
                    Button {
                        text.wrappedValue = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let helperText {
                Text(helperText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Step 3: Bundled Apps & Emulators

    private var appsStepView: some View {
        let _ = wizardRefreshTick
        let checker = EmulatorUpdateChecker(searchDirectories: wizardSearchDirectories)
        let featuredIDs = ["retroarch", "dolphin", "pcsx2", "duckstation", "ppsspp"]
        let displayedDescriptors: [ManagedEmulatorDescriptor] = showAllWizardEmulators
            ? EmulatorCatalog.all.filter { $0.id != "es-de" }
            : featuredIDs.compactMap { EmulatorCatalog.descriptor(id: $0) }
        let displayedStatuses = displayedDescriptors.map { checker.inspectLocal(descriptor: $0) }
        let isBusy = wizardInstallingID != nil

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(CartridgeBayL10n.tr("wizard.appsHeading", "内置程序与模拟器一键自动安装"))
                    .font(.headline)
                Spacer()
                if isBusy {
                    Button(CartridgeBayL10n.tr("wizard.stopBatch", "停止")) {
                        wizardInstallTask?.cancel()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        installRecommendedBundle()
                    } label: {
                        Label(
                            CartridgeBayL10n.tr("wizard.installBundle", "推荐套件"),
                            systemImage: "sparkles"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(CartridgeBayL10n.tr("wizard.installBundleHelp", "一键安装 ES-DE + RetroArch"))

                    Button {
                        installAllInWizard()
                    } label: {
                        Label(
                            CartridgeBayL10n.tr("wizard.installAll", "一键安装全部"),
                            systemImage: "arrow.down.circle.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help(CartridgeBayL10n.tr("wizard.installAllHelp", "自动下载并安装 ES-DE 及全部 15 款模拟器到模拟器目录"))
                }
            }

            if let message = wizardInstallMessage {
                HStack(spacing: 8) {
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Text(message)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.accentColor.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if let error = wizardInstallError {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                        Spacer()
                    }
                    if !wizardFailedDescriptors.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(wizardFailedDescriptors, id: \.id) { descriptor in
                                    Button {
                                        NSWorkspace.shared.open(descriptor.preferredDownloadPageURL)
                                    } label: {
                                        Label(
                                            CartridgeBayL10n.fmt("wizard.openManualDownload", "手动下载 %@", descriptor.displayName),
                                            systemImage: "arrow.up.right.square"
                                        )
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                                Button {
                                    let dir = effectiveEmulatorsURL
                                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                    NSWorkspace.shared.open(dir)
                                } label: {
                                    Label(CartridgeBayL10n.tr("wizard.openEmulatorsFolder", "打开 emulators 文件夹"), systemImage: "folder")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            // ES-DE Bundled / Installed Status Card
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "tv.fill")
                            .font(.title3)
                            .foregroundStyle(isEffectiveESDEInstalled ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("ES-DE（大屏手柄前端）")
                                    .font(.subheadline.bold())
                                if isEffectiveESDEBundled {
                                    statusPill(CartridgeBayL10n.tr("wizard.bundledInApp", "已内置于 App"), color: .green)
                                } else if isEffectiveESDEInstalled {
                                    statusPill(CartridgeBayL10n.tr("wizard.ready", "已就绪"), color: .green)
                                } else {
                                    statusPill(CartridgeBayL10n.tr("wizard.notFound", "未安装"), color: .orange)
                                }
                            }
                            Text(effectiveESDEAppURL.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()

                        if wizardInstallingID == "es-de" {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(CartridgeBayL10n.tr("wizard.downloading", "下载配置中…"))
                                    .font(.caption)
                            }
                        } else if !isEffectiveESDEInstalled {
                            Button(CartridgeBayL10n.tr("wizard.autoInstallESDE", "一键下载安装")) {
                                if let esde = EmulatorCatalog.descriptor(id: "es-de") {
                                    installSingleInWizard(esde)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(isBusy)
                        }
                    }

                    if !isEffectiveESDEInstalled {
                        HStack(spacing: 8) {
                            Button(CartridgeBayL10n.tr("wizard.pickESDEApp", "选择已有 ES-DE.app…")) {
                                if let app = pickAppBundle() {
                                    esdeAppOverride = app.path
                                }
                            }
                            .controlSize(.small)
                            .disabled(isBusy)

                            Button(CartridgeBayL10n.tr("wizard.openWebsite", "官网手动下载")) {
                                if let url = URL(string: "https://es-de.org/#Download") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(4)
            }

            // Other Emulators Auto-Download & Install List
            GroupBox {
                VStack(spacing: 8) {
                    HStack {
                        Text(CartridgeBayL10n.tr("wizard.coreEmulators", "独立模拟器（点击直接下载 DMG/压缩包并自动安装到模拟器目录）"))
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(showAllWizardEmulators
                            ? CartridgeBayL10n.tr("wizard.showFeatured", "仅显示常用 5 款")
                            : CartridgeBayL10n.tr("wizard.showAllEmulators", "展开全部 15 款")) {
                            showAllWizardEmulators.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }

                    Divider()

                    ForEach(displayedStatuses, id: \.id) { status in
                        let isInstalled = status.installedAppURL != nil
                        let isBundled = status.installedAppURL.map {
                            BundledAppsLocator.isBundledApp($0, in: BundledAppsLocator.defaultDirectory)
                        } ?? false
                        HStack {
                            Image(systemName: isInstalled ? "checkmark.circle.fill" : "arrow.down.circle")
                                .foregroundStyle(isInstalled ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(status.descriptor.displayName)
                                        .font(.subheadline.weight(.medium))
                                    if isBundled {
                                        statusPill(CartridgeBayL10n.tr("wizard.bundledShort", "内置"), color: .green)
                                    } else if let ver = status.installedVersion {
                                        Text(ver)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(status.descriptor.localizedSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()

                            if wizardInstallingID == status.id {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(CartridgeBayL10n.tr("wizard.downloading", "下载配置中…"))
                                        .font(.caption)
                                }
                            } else if isInstalled {
                                Text(CartridgeBayL10n.tr("wizard.installed", "已就绪"))
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            } else {
                                Button(CartridgeBayL10n.tr("wizard.autoInstallButton", "一键下载安装")) {
                                    installSingleInWizard(status.descriptor)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isBusy)
                            }
                        }
                        if status.id != displayedStatuses.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(4)
            }

            Text(CartridgeBayL10n.fmt(
                "wizard.installDestinationNote",
                "自动下载解压后将直接配置到：%@（已自动移除 macOS 隔离属性）",
                effectiveEmulatorsURL.path
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Step 4: Cores & Scraper

    private var extrasStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(CartridgeBayL10n.tr("wizard.extrasHeading", "下载 RetroArch 核心、素材包与选择封面刮削器"))
                .font(.headline)

            wizardRetroArchCoresCard
            wizardRetroArchAssetsCard
            wizardScraperSelectionCard
        }
    }

    private var wizardRetroArchAssetsCard: some View {
        let installed = viewModel.isRetroArchAssetsInstalled

        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "textformat.abc.dottedunderline")
                        .font(.title3)
                        .foregroundStyle(installed ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(CartridgeBayL10n.tr("wizard.assetsTitle", "RetroArch 官方素材与中文字体包"))
                                .font(.subheadline.bold())
                            statusPill(
                                installed
                                    ? CartridgeBayL10n.tr("wizard.ready", "已就绪")
                                    : CartridgeBayL10n.tr("wizard.recommendedDownload", "建议下载"),
                                color: installed ? .green : .orange
                            )
                        }
                        Text(CartridgeBayL10n.tr("wizard.assetsSubtitle", "包含菜单图标、中文字体（解决中文方块乱码）、手柄自动配置与核心信息文件（约 72 MB）"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if viewModel.isDownloadingRetroArchAssets {
                        Button(CartridgeBayL10n.tr("bios.core.stopBatch", "停止下载")) {
                            viewModel.cancelRetroArchAssetsDownload()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button(
                            installed
                                ? CartridgeBayL10n.tr("wizard.redownloadAssets", "重新下载")
                                : CartridgeBayL10n.tr("wizard.downloadAssets", "一键下载素材包")
                        ) {
                            viewModel.downloadRetroArchAssets()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                if let progress = viewModel.retroArchAssetsProgressText {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(progress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(4)
        }
    }

    private var wizardRetroArchCoresCard: some View {
        let _ = viewModel.biosAuditRevision
        let coreStatuses = viewModel.inspectRetroArchCoreStatuses()
        let installedCount = coreStatuses.filter(\.isInstalled).count
        let missingCount = coreStatuses.count - installedCount

        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "cpu.fill")
                        .font(.title3)
                        .foregroundStyle(missingCount == 0 && !coreStatuses.isEmpty ? .green : Color.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(CartridgeBayL10n.tr("wizard.coresTitle", "RetroArch 游戏核心"))
                                .font(.subheadline.bold())
                            statusPill(
                                CartridgeBayL10n.fmt("wizard.coresSummary", "已安装 %d / %d", installedCount, coreStatuses.count),
                                color: missingCount == 0 && !coreStatuses.isEmpty ? .green : .indigo
                            )
                        }
                        Text(CartridgeBayL10n.tr("wizard.coresSubtitle", "下载 FC / SFC / GBA / N64 / PS1 / MD / Saturn / 街机等常用 RetroArch .dylib 核心"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if viewModel.isBatchDownloadingCores {
                        Button(CartridgeBayL10n.tr("bios.core.stopBatch", "停止下载")) {
                            viewModel.cancelBatchCoreDownload()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        Button(CartridgeBayL10n.tr("bios.core.downloadAll", "一键下载缺失核心")) {
                            viewModel.downloadAllMissingRetroArchCores()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(missingCount == 0 || viewModel.downloadingCoreFilename != nil)
                    }
                }

                if let coreProgress = viewModel.batchCoreDownloadProgressText {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(coreProgress)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(4)
        }
    }

    private var wizardScraperSelectionCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                    Text(CartridgeBayL10n.tr("wizard.scraperTitle", "封面与元数据刮削器"))
                        .font(.subheadline.bold())
                    Spacer()
                    Picker("", selection: $scraperDraft.provider) {
                        ForEach(ScraperProviderKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }

                switch scraperDraft.provider {
                case .libretroThumbnails:
                    Label(
                        CartridgeBayL10n.tr("settings.scraper.libretroReady", "无需注册账号或填写任何 API Key，开箱即用！"),
                        systemImage: "checkmark.seal.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)

                case .steamGridDB:
                    HStack(spacing: 8) {
                        SecureField("SteamGridDB API Key", text: $scraperDraft.steamGridDBAPIKey)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            if let url = URL(string: "https://www.steamgriddb.com/profile/preferences/api") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("wizard.getAPIKey", "获取 Key"), systemImage: "arrow.up.right.square")
                        }
                        .controlSize(.small)
                    }

                case .igdb:
                    HStack(spacing: 8) {
                        TextField("Client ID", text: $scraperDraft.igdbClientID)
                            .textFieldStyle(.roundedBorder)
                        SecureField("Client Secret", text: $scraperDraft.igdbClientSecret)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            if let url = URL(string: "https://dev.twitch.tv/console/apps") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("wizard.getAPIKey", "获取 Key"), systemImage: "arrow.up.right.square")
                        }
                        .controlSize(.small)
                    }

                case .screenScraper:
                    HStack(spacing: 8) {
                        TextField("Dev ID", text: $scraperDraft.screenScraperDevID)
                            .textFieldStyle(.roundedBorder)
                        SecureField("Dev Password", text: $scraperDraft.screenScraperDevPassword)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            if let url = URL(string: "https://www.screenscraper.fr/webapi2.php") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Label(CartridgeBayL10n.tr("wizard.getAPIKey", "获取 Key"), systemImage: "arrow.up.right.square")
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(4)
        }
    }

    private func installSingleInWizard(_ descriptor: ManagedEmulatorDescriptor) {
        guard wizardInstallingID == nil else { return }
        let targetDir = effectiveEmulatorsURL
        wizardInstallingID = descriptor.id
        wizardInstallError = nil
        wizardFailedDescriptors = []
        wizardInstallMessage = CartridgeBayL10n.fmt(
            "wizard.installingProgress",
            "正在下载 %@ 安装包并自动解压配置到 %@…",
            descriptor.displayName,
            targetDir.lastPathComponent
        )

        wizardInstallTask = Task {
            do {
                let result = try await viewModel.downloadAndInstallEmulator(
                    descriptor: descriptor,
                    into: targetDir
                )
                if descriptor.id == "es-de" && esdeAppOverride.isEmpty {
                    esdeAppOverride = result.installedAppURL.path
                }
                let ver = result.installedVersion.map { " (\($0))" } ?? ""
                wizardInstallingID = nil
                wizardInstallTask = nil
                wizardRefreshTick += 1
                wizardInstallMessage = CartridgeBayL10n.fmt(
                    "wizard.installSuccess",
                    "已自动安装 %@%@ 到 %@",
                    descriptor.displayName,
                    ver,
                    result.installedAppURL.path
                )
            } catch {
                wizardInstallingID = nil
                wizardInstallTask = nil
                wizardInstallMessage = nil
                wizardFailedDescriptors = [descriptor]
                wizardInstallError = CartridgeBayL10n.fmt(
                    "wizard.installFailed",
                    "%@ 自动安装失败：%@",
                    descriptor.displayName,
                    error.localizedDescription
                )
            }
        }
    }

    private func installRecommendedBundle() {
        let descriptors = ["es-de", "retroarch"].compactMap { EmulatorCatalog.descriptor(id: $0) }
        installBatchInWizard(
            descriptors: descriptors,
            alreadyReadyMessage: CartridgeBayL10n.tr("wizard.bundleAlreadyReady", "ES-DE 与 RetroArch 均已就绪，无需重复安装。")
        )
    }

    private func installAllInWizard() {
        showAllWizardEmulators = true
        installBatchInWizard(
            descriptors: EmulatorCatalog.all.filter(\.supportsAutomatedInstall),
            alreadyReadyMessage: CartridgeBayL10n.tr("wizard.allAlreadyReady", "ES-DE 与全部模拟器均已就绪，无需重复安装。")
        )
    }

    private func installBatchInWizard(
        descriptors: [ManagedEmulatorDescriptor],
        alreadyReadyMessage: String
    ) {
        guard wizardInstallingID == nil else { return }
        let targetDir = effectiveEmulatorsURL
        let checker = EmulatorUpdateChecker(searchDirectories: wizardSearchDirectories)
        let queue = descriptors.filter { checker.inspectLocal(descriptor: $0).installedAppURL == nil }

        guard !queue.isEmpty else {
            wizardInstallError = nil
            wizardInstallMessage = alreadyReadyMessage
            return
        }

        wizardInstallError = nil
        wizardFailedDescriptors = []
        wizardInstallTask = Task {
            var installedNames: [String] = []
            var failedDescriptors: [ManagedEmulatorDescriptor] = []
            var failedItems: [String] = []

            for (index, descriptor) in queue.enumerated() {
                if Task.isCancelled { break }
                wizardInstallingID = descriptor.id
                wizardInstallMessage = CartridgeBayL10n.fmt(
                    "wizard.batchProgress",
                    "正在安装 (%d/%d)：%@ → %@…",
                    index + 1,
                    queue.count,
                    descriptor.displayName,
                    targetDir.lastPathComponent
                )
                do {
                    let result = try await viewModel.downloadAndInstallEmulator(
                        descriptor: descriptor,
                        into: targetDir
                    )
                    if descriptor.id == "es-de" && esdeAppOverride.isEmpty {
                        esdeAppOverride = result.installedAppURL.path
                    }
                    installedNames.append(descriptor.displayName)
                    wizardRefreshTick += 1
                } catch {
                    failedDescriptors.append(descriptor)
                    failedItems.append("\(descriptor.displayName)（\(error.localizedDescription)）")
                }
            }

            let wasCancelled = Task.isCancelled
            wizardInstallingID = nil
            wizardInstallTask = nil

            if wasCancelled {
                wizardInstallMessage = CartridgeBayL10n.fmt(
                    "wizard.batchCancelled",
                    "已停止批量安装：已完成 %d 款（%@）",
                    installedNames.count,
                    installedNames.joined(separator: "、")
                )
            } else if failedItems.isEmpty {
                wizardInstallMessage = CartridgeBayL10n.fmt(
                    "wizard.batchAllSuccess",
                    "已全部安装完成（共 %d 款），均已配置到 %@",
                    installedNames.count,
                    targetDir.path
                )
            } else {
                wizardInstallMessage = CartridgeBayL10n.fmt(
                    "wizard.batchPartialSuccess",
                    "批量安装完成：成功 %d 款，失败 %d 款",
                    installedNames.count,
                    failedItems.count
                )
                wizardFailedDescriptors = failedDescriptors
                wizardInstallError = failedItems.joined(separator: "\n")
            }
        }
    }

    private func statusPill(_ title: String, color: Color) -> some View {
        Text(title)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    // MARK: - Step 5: Global Graphics & Core Presets

    private var graphicsStepView: some View {
        let supportedNames = EmulatorCatalog.all
            .filter { EmulatorConfigSyncService.supportedEmulatorIDs.contains($0.id) }
            .map(\.displayName)
            .joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(CartridgeBayL10n.tr("wizard.graphics.heading", "为所有核心与模拟器应用统一画质预设"))
                    .font(.headline)
                Text(CartridgeBayL10n.tr("wizard.graphics.subtitle", "选择一个画质档位或微调参数，完成向导时将自动同步到 RetroArch 及主流独立模拟器。后续可在「设置 → 画质与显示」或游戏详情页单独微调任意核心。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                ForEach(GraphicsQualityTier.allCases) { tier in
                    let isSelected = graphicsDraft.matchingTier == tier
                    Button {
                        graphicsDraft = tier.profile
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: tier.systemImage)
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                Text(tier.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if tier == .balancedHD {
                                    Text(CartridgeBayL10n.tr("wizard.recommended", "推荐"))
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15))
                                        .foregroundStyle(Color.accentColor)
                                        .clipShape(Capsule())
                                }
                            }
                            Text(tier.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.22), lineWidth: isSelected ? 1.8 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(CartridgeBayL10n.tr("wizard.graphics.customParams", "细节微调"))
                    .font(.subheadline.weight(.semibold))

                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        Text(CartridgeBayL10n.tr("preset.resolution", "内渲染分辨率"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $graphicsDraft.internalResolutionScale) {
                            ForEach(ResolutionScalePreset.allCases) { scale in
                                Text(scale.title).tag(scale)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 240)
                    }

                    GridRow {
                        Text(CartridgeBayL10n.tr("preset.aspect", "画面比例"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: $graphicsDraft.aspectRatio) {
                            ForEach(AspectRatioPreset.allCases) { ratio in
                                Text(ratio.title).tag(ratio)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 240)
                    }
                }

                Divider()

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    Toggle(CartridgeBayL10n.tr("preset.fullscreen", "启动即全屏"), isOn: $graphicsDraft.launchFullscreen)
                    Toggle(CartridgeBayL10n.tr("preset.integerScaling", "整数像素缩放（2D 像素更锐利）"), isOn: $graphicsDraft.integerScaling)
                    Toggle(CartridgeBayL10n.tr("preset.vsync", "开启垂直同步 (VSync)"), isOn: $graphicsDraft.vsyncEnabled)
                    Toggle(CartridgeBayL10n.tr("preset.controllerAuto", "自动配置手柄 (SDL2)"), isOn: $graphicsDraft.controllerAutoConfig)
                }
                .font(.callout)
            }
            .padding(14)
            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Toggle(CartridgeBayL10n.tr("wizard.graphics.applyOnFinish", "完成向导时立即同步到所有支持的模拟器与核心（自动备份原配置）"), isOn: $applyGraphicsOnFinish)
                    .font(.callout.weight(.medium))
                Text(CartridgeBayL10n.fmt("wizard.graphics.supportedTargets", "覆盖范围：%@", supportedNames))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Actions

    private func finishSetup() {
        viewModel.saveScraperConfig(scraperDraft)
        if applyGraphicsOnFinish {
            viewModel.applyEmulatorPresets(
                profile: graphicsDraft,
                emulatorIDs: EmulatorConfigSyncService.supportedEmulatorIDs
            )
        } else {
            viewModel.emulatorPresetProfile = graphicsDraft
            try? graphicsDraft.save()
        }
        viewModel.completeSetupWizard(
            mode: selectedMode,
            portableRoot: portableRoot,
            romsOverride: romsOverride,
            biosOverride: biosOverride,
            emulatorsOverride: emulatorsOverride,
            esdeDataOverride: esdeDataOverride,
            esdeAppOverride: esdeAppOverride
        )
        dismiss()
    }

    private func pickDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func pickAppBundle() -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.treatsFilePackagesAsDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
