import AppKit
import CartridgeBayCore
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: LibraryViewModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let _ = viewModel.localizationRevision

        NavigationSplitView {
            SidebarView(viewModel: viewModel)
        } detail: {
            VStack(spacing: 0) {
                if viewModel.isESDERunning {
                    esdeLockBanner
                }
                if let update = viewModel.availableAppUpdate {
                    appUpdateBanner(update)
                }
                if viewModel.isMultiSelectMode {
                    batchSelectionBanner
                }
                CoverWallView(viewModel: viewModel)
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.isESDERunning)
            .animation(.easeInOut(duration: 0.2), value: viewModel.availableAppUpdate != nil)
            .animation(.easeInOut(duration: 0.16), value: viewModel.isMultiSelectMode)
            .navigationTitle(viewModel.currentTitle)
            .navigationSubtitle(CartridgeBayL10n.fmt("library.gameCount", "%d 款游戏", viewModel.filteredGames.count))
            .searchable(text: $viewModel.searchText, prompt: CartridgeBayL10n.tr("library.searchPrompt", "搜索游戏、类型或开发商"))
            .toolbar {
                toolbarContent
            }
        }
        .inspector(isPresented: $viewModel.isInspectorPresented) {
            GameInspectorView(viewModel: viewModel)
                .inspectorColumnWidth(min: 270, ideal: 310, max: 380)
        }
        .sheet(isPresented: $viewModel.isImportSheetPresented) {
            ROMImportSheet(viewModel: viewModel)
        }
        .sheet(item: $viewModel.editingGame) { game in
            GameEditorSheet(game: game, viewModel: viewModel)
        }
        .sheet(item: $viewModel.coreSettingsGame) { game in
            CoreGraphicsSettingsSheet(game: game, viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isScrapeSheetPresented) {
            ScrapeProgressSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isEmulatorManagerPresented) {
            EmulatorManagerSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSaveManagerPresented) {
            SaveManagerSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSetupWizardPresented) {
            SetupWizardSheet(viewModel: viewModel)
                .interactiveDismissDisabled(!viewModel.hasCompletedSetup)
        }
        .sheet(isPresented: $viewModel.isDeleteConfirmPresented) {
            deleteConfirmationSheet
        }
        .alert(
            "CartridgeBay",
            isPresented: Binding(
                get: { viewModel.alertMessage != nil },
                set: { presented in
                    if !presented {
                        viewModel.alertMessage = nil
                        viewModel.alertActionTitle = nil
                        viewModel.alertActionURL = nil
                    }
                }
            )
        ) {
            if let actionURL = viewModel.alertActionURL {
                Button(viewModel.alertActionTitle ?? CartridgeBayL10n.tr("emulator.action.website", "前往官方下载页")) {
                    NSWorkspace.shared.open(actionURL)
                }
            }
            Button(CartridgeBayL10n.tr("common.ok", "好"), role: .cancel) {
                // Alert dismisses automatically via the bound alertMessage setter.
            }
        } message: {
            Text(viewModel.alertMessage ?? "")
        }
        .task {
            await viewModel.loadLibrary()
            if viewModel.autoCheckAppUpdates {
                await viewModel.checkForAppUpdates(userInitiated: false)
            }
        }
    }

    private func appUpdateBanner(_ release: AppReleaseInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text(CartridgeBayL10n.fmt("banner.updateAvailable", "发现 CartridgeBay 新版本 %@（当前 %@）", release.tagName, viewModel.currentAppVersion))
                .font(.callout)
            Spacer()
            Button(CartridgeBayL10n.tr("banner.download", "前往下载")) {
                NSWorkspace.shared.open(release.dmgDownloadURL ?? release.releaseURL)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button(CartridgeBayL10n.tr("banner.dismiss", "忽略")) {
                viewModel.dismissAppUpdateBanner()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.accentColor.opacity(0.12))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var batchSelectionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text(CartridgeBayL10n.fmt(
                "batch.selectedCount",
                "已选择 %d / %d 款游戏",
                viewModel.multiSelectedGameIDs.count,
                viewModel.filteredGames.count
            ))
            .font(.callout.weight(.medium))

            Spacer()

            Button(CartridgeBayL10n.tr("batch.selectAll", "全选")) {
                viewModel.selectAllFilteredGamesForBatch()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.filteredGames.isEmpty)

            Button(CartridgeBayL10n.tr("batch.clear", "取消全选")) {
                viewModel.clearMultiSelection()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.multiSelectedGameIDs.isEmpty)

            Button(role: .destructive) {
                viewModel.requestDeleteSelectedMultiGames()
            } label: {
                Label(CartridgeBayL10n.tr("batch.deleteSelected", "移入废纸篓…"), systemImage: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
            .disabled(viewModel.multiSelectedGameIDs.isEmpty || viewModel.isESDERunning)

            Button(CartridgeBayL10n.tr("batch.done", "退出多选")) {
                viewModel.toggleMultiSelectMode()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.accentColor.opacity(0.08))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var deleteConfirmationSheet: some View {
        let targets = viewModel.pendingDeleteGames
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(targets.count == 1
                        ? CartridgeBayL10n.fmt("delete.confirmSingleTitle", "将「%@」移入废纸篓？", targets[0].name)
                        : CartridgeBayL10n.fmt("delete.confirmBatchTitle", "将选中的 %d 款游戏移入废纸篓？", targets.count))
                        .font(.headline)
                    Text(CartridgeBayL10n.tr("delete.confirmSubtitle", "ROM 文件（含 .cue/.m3u 伴随轨）将被移至系统废纸篓，并从 gamelist.xml 移除记录，可随时从废纸篓恢复。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if targets.count > 1 {
                List(targets.prefix(50)) { game in
                    HStack {
                        Text(game.name)
                            .lineLimit(1)
                        Spacer()
                        Text(game.systemName.uppercased())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(height: min(180, max(72, CGFloat(targets.count) * 26 + 12)))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if !viewModel.isDemoMode {
                Toggle(
                    CartridgeBayL10n.tr("delete.includeMedia", "同时将本地封面、截图等媒体文件移入废纸篓"),
                    isOn: $viewModel.deleteMediaWithROM
                )
                .font(.callout)
            }

            HStack {
                Spacer()
                Button(CartridgeBayL10n.tr("common.cancel", "取消")) {
                    viewModel.pendingDeleteGames = []
                    viewModel.isDeleteConfirmPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Button(role: .destructive) {
                    viewModel.confirmDeletePendingGames()
                } label: {
                    Text(CartridgeBayL10n.tr("delete.confirmAction", "移入废纸篓"))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private var esdeLockBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.orange)
            Text(CartridgeBayL10n.tr("banner.esdeLock", "检测到 ES-DE 正在运行，已锁定本地 gamelist.xml 写入。退出 ES-DE 后将自动同步刷新。"))
                .font(.callout)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.14))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) {
            Button {
                viewModel.presentImportPicker()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.import", "导入"), systemImage: "plus.square.on.square")
            }
            .help(CartridgeBayL10n.tr("toolbar.importHelp", "导入 ROM 文件或文件夹 (⌘I)"))

            Button {
                viewModel.scrapeMissingCoversInCurrentView()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.scrape", "刮削"), systemImage: "sparkles")
            }
            .disabled(viewModel.isESDERunning || viewModel.isDemoMode)
            .help(CartridgeBayL10n.tr("toolbar.scrapeHelp", "为当前视图缺失封面的游戏联网刮削 (⌘⇧S)"))

            Button {
                viewModel.openEmulatorManager()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.emulators", "模拟器"), systemImage: "cpu")
            }
            .help(CartridgeBayL10n.tr("toolbar.emulatorsHelp", "打开模拟器安装、更新与画质配置中心 (⌘⇧E)"))

            Button {
                viewModel.toggleMultiSelectMode()
            } label: {
                Label(
                    CartridgeBayL10n.tr("toolbar.multiSelect", "多选"),
                    systemImage: viewModel.isMultiSelectMode ? "checkmark.circle.fill" : "checkmark.circle"
                )
            }
            .help(CartridgeBayL10n.tr("toolbar.multiSelectHelp", "开启批量选择模式（用于批量删除等操作）"))

            Button {
                viewModel.openSaveManager()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.saves", "存档"), systemImage: "externaldrive.badge.icloud")
            }
            .help(CartridgeBayL10n.tr("toolbar.savesHelp", "集中管理存档快照与 iCloud 同步 (⌘⇧V)"))

            if !viewModel.availableGenres.isEmpty {
                Menu {
                    Button {
                        viewModel.selectedGenre = nil
                    } label: {
                        HStack {
                            Text(CartridgeBayL10n.tr("toolbar.allGenres", "全部分类"))
                            if viewModel.selectedGenre == nil {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                    Divider()
                    ForEach(viewModel.availableGenres, id: \.self) { genre in
                        Button {
                            viewModel.selectedGenre = genre
                        } label: {
                            HStack {
                                Text(genre)
                                if viewModel.selectedGenre == genre {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        viewModel.selectedGenre ?? CartridgeBayL10n.tr("toolbar.genre", "分类"),
                        systemImage: viewModel.selectedGenre == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                    )
                }
                .help(CartridgeBayL10n.tr("toolbar.genreHelp", "按类型/分类筛选"))
            }

            Menu {
                Picker(CartridgeBayL10n.tr("toolbar.sortOrder", "排序方式"), selection: $viewModel.sortOrder) {
                    ForEach(GameSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.sort", "排序"), systemImage: "arrow.up.arrow.down")
            }
            .help(CartridgeBayL10n.tr("toolbar.sortHelp", "调整排序方式"))

            HStack(spacing: 6) {
                Image(systemName: "square.grid.3x3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $viewModel.coverScale, in: 120...260)
                    .frame(width: 90)
                Image(systemName: "square.grid.2x2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .help(CartridgeBayL10n.tr("toolbar.coverSizeHelp", "调整封面大小"))

            Button {
                Task {
                    await viewModel.loadLibrary()
                }
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.refresh", "刷新"), systemImage: "arrow.clockwise")
            }
            .help(CartridgeBayL10n.tr("toolbar.refreshHelp", "重新扫描 ROM 与 gamelist.xml"))

            Button {
                viewModel.isInspectorPresented.toggle()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.inspector", "详情"), systemImage: "sidebar.right")
            }
            .help(CartridgeBayL10n.tr("toolbar.inspectorHelp", "显示或隐藏游戏详情栏"))

            Button {
                openSettings()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.settings", "设置"), systemImage: "gearshape")
            }
            .help(CartridgeBayL10n.tr("toolbar.settingsHelp", "打开通用、画质与刮削器设置 (⌘,)"))
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                viewModel.launchBigPicture()
            } label: {
                Label(CartridgeBayL10n.tr("toolbar.bigPicture", "大屏模式"), systemImage: "tv")
            }
            .buttonStyle(.borderedProminent)
            .help(CartridgeBayL10n.tr("toolbar.bigPictureHelp", "隐藏桌面端并启动 ES-DE.app"))
        }
    }
}
