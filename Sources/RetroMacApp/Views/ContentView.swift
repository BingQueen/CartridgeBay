import AppKit
import RetroMacCore
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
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
                CoverWallView(viewModel: viewModel)
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.isESDERunning)
            .animation(.easeInOut(duration: 0.2), value: viewModel.availableAppUpdate != nil)
            .navigationTitle(viewModel.currentTitle)
            .navigationSubtitle("\(viewModel.filteredGames.count) 款游戏")
            .searchable(text: $viewModel.searchText, prompt: "搜索游戏、类型或开发商")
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
        .sheet(isPresented: $viewModel.isScrapeSheetPresented) {
            ScrapeProgressSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isEmulatorManagerPresented) {
            EmulatorManagerSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSaveManagerPresented) {
            SaveManagerSheet(viewModel: viewModel)
        }
        .alert(
            "RetroMac",
            isPresented: Binding(
                get: { viewModel.alertMessage != nil },
                set: { presented in
                    if !presented {
                        viewModel.alertMessage = nil
                    }
                }
            )
        ) {
            Button("好", role: .cancel) {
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
            Text("发现 RetroMac 新版本 \(release.tagName)（当前 \(viewModel.currentAppVersion)）")
                .font(.callout)
            Spacer()
            Button("前往下载") {
                NSWorkspace.shared.open(release.dmgDownloadURL ?? release.releaseURL)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            Button("忽略") {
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

    private var esdeLockBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(.orange)
            Text("检测到 ES-DE 正在运行，已锁定本地 gamelist.xml 写入。退出 ES-DE 后将自动同步刷新。")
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
                Label("导入", systemImage: "plus.square.on.square")
            }
            .help("导入 ROM 文件或文件夹 (⌘I)")

            Button {
                viewModel.scrapeMissingCoversInCurrentView()
            } label: {
                Label("刮削", systemImage: "sparkles")
            }
            .disabled(viewModel.isESDERunning || viewModel.isDemoMode)
            .help("为当前视图缺失封面的游戏联网刮削 (⌘⇧S)")

            Button {
                viewModel.openEmulatorManager()
            } label: {
                Label("模拟器", systemImage: "cpu")
            }
            .help("打开模拟器安装、更新与画质配置中心 (⌘⇧E)")

            Button {
                viewModel.openSaveManager()
            } label: {
                Label("存档", systemImage: "externaldrive.badge.icloud")
            }
            .help("集中管理存档快照与 iCloud 同步 (⌘⇧V)")

            if !viewModel.availableGenres.isEmpty {
                Menu {
                    Button {
                        viewModel.selectedGenre = nil
                    } label: {
                        HStack {
                            Text("全部分类")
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
                        viewModel.selectedGenre ?? "分类",
                        systemImage: viewModel.selectedGenre == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
                    )
                }
                .help("按类型/分类筛选")
            }

            Menu {
                Picker("排序方式", selection: $viewModel.sortOrder) {
                    ForEach(GameSortOrder.allCases) { order in
                        Text(order.title).tag(order)
                    }
                }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down")
            }
            .help("调整排序方式")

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
            .help("调整封面大小")

            Button {
                Task {
                    await viewModel.loadLibrary()
                }
            } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .help("重新扫描 ROM 与 gamelist.xml")

            Button {
                viewModel.isInspectorPresented.toggle()
            } label: {
                Label("详情", systemImage: "sidebar.right")
            }
            .help("显示或隐藏游戏详情栏")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                viewModel.launchBigPicture()
            } label: {
                Label("大屏模式", systemImage: "tv")
            }
            .buttonStyle(.borderedProminent)
            .help("隐藏桌面端并启动 ES-DE.app")
        }
    }
}
