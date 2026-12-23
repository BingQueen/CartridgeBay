import CartridgeBayCore
import SwiftUI

struct SidebarView: View {
    @Bindable var viewModel: LibraryViewModel

    var body: some View {
        let _ = viewModel.localizationRevision

        List(selection: $viewModel.selectedFilter) {
            Section(CartridgeBayL10n.tr("sidebar.library", "媒体库")) {
                sidebarRow(
                    title: CartridgeBayL10n.tr("sidebar.allGames", "全部游戏"),
                    systemImage: "square.grid.2x2",
                    count: viewModel.visibleGamesCount
                )
                .tag(SidebarFilter.allGames)

                sidebarRow(
                    title: CartridgeBayL10n.tr("sidebar.favorites", "我的收藏"),
                    systemImage: "star.fill",
                    count: viewModel.favoritesCount
                )
                .tag(SidebarFilter.favorites)

                sidebarRow(
                    title: CartridgeBayL10n.tr("sidebar.recentlyPlayed", "最近游玩"),
                    systemImage: "clock.fill",
                    count: viewModel.recentlyPlayedCount
                )
                .tag(SidebarFilter.recentlyPlayed)
            }

            Section(CartridgeBayL10n.tr("sidebar.systems", "机种")) {
                if viewModel.systemsWithGames.isEmpty {
                    Text(CartridgeBayL10n.tr("sidebar.noSystems", "暂无游戏目录"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.systemsWithGames) { system in
                        sidebarRow(
                            title: system.fullName,
                            systemImage: iconName(for: system.name),
                            count: viewModel.gameCountsBySystem[system.name] ?? 0
                        )
                        .tag(SidebarFilter.system(system.name))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        .safeAreaInset(edge: .bottom) {
            statusFooter
        }
    }

    private func sidebarRow(title: String, systemImage: String, count: Int) -> some View {
        HStack {
            Label {
                Text(title)
                    .lineLimit(1)
            } icon: {
                Image(systemName: systemImage)
            }
            Spacer(minLength: 6)
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var statusFooter: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if viewModel.gamepadService.isControllerConnected {
                    let names = viewModel.gamepadService.connectedControllerNames.joined(separator: ", ")
                    Image(systemName: "gamecontroller.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                        .help(CartridgeBayL10n.fmt("sidebar.gamepadHelp", "已连接手柄：%@（方向键选封面 · A 启动 · Y 收藏 · L/R 切分类 · Home 进 ES-DE）", names))
                }
                if viewModel.isDemoMode {
                    Button(CartridgeBayL10n.tr("sidebar.exitDemo", "退出演示")) {
                        viewModel.exitDemoLibrary()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)
        }
    }

    private var statusDotColor: Color {
        if viewModel.isESDERunning {
            return .orange
        }
        if viewModel.launchService.isLaunchingOrRunning {
            return .green
        }
        if viewModel.isDemoMode {
            return .purple
        }
        return .secondary.opacity(0.6)
    }

    private var statusText: String {
        if viewModel.isESDERunning {
            return CartridgeBayL10n.tr("status.esdeLockedShort", "ES-DE 运行中（只读锁）")
        }
        if let emu = viewModel.launchService.runningEmulatorLabel {
            return CartridgeBayL10n.fmt("status.runningEmulator", "正在运行：%@", emu)
        }
        if viewModel.isDemoMode {
            return CartridgeBayL10n.tr("status.demoModeShort", "演示模式")
        }
        return viewModel.statusMessage ?? CartridgeBayL10n.tr("status.ready", "就绪")
    }

    private func iconName(for systemName: String) -> String {
        switch systemName.lowercased() {
        case "gba", "gb", "gbc", "psp", "nds", "3ds", "psvita":
            return "gamecontroller.fill"
        case "psx", "ps2", "ps3", "gc", "wii", "wiiu", "dreamcast", "saturn":
            return "opticaldisc.fill"
        case "arcade", "mame", "fbneo", "neogeo":
            return "arcade.stick"
        default:
            return "tv.fill"
        }
    }
}
