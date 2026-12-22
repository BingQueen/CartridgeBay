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
                CoverWallView(viewModel: viewModel)
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.isESDERunning)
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
            Button("好", role: .cancel) {}
        } message: {
            Text(viewModel.alertMessage ?? "")
        }
        .task {
            await viewModel.loadLibrary()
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
