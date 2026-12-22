import RetroMacCore
import SwiftUI

struct CoverWallView: View {
    @Bindable var viewModel: LibraryViewModel

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: viewModel.coverScale, maximum: viewModel.coverScale + 44), spacing: 20)]
    }

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.games.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text("正在扫描 ES-DE 媒体库…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredGames.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                        ForEach(viewModel.filteredGames) { game in
                            GameCoverTile(
                                game: game,
                                isSelected: viewModel.selectedGameID == game.id,
                                isRunning: viewModel.launchService.runningGameID == game.id,
                                onSelect: {
                                    viewModel.selectedGameID = game.id
                                },
                                onLaunch: {
                                    viewModel.selectedGameID = game.id
                                    viewModel.launchGame(game)
                                },
                                onToggleFavorite: {
                                    viewModel.toggleFavorite(for: game)
                                },
                                onRevealInFinder: {
                                    viewModel.revealInFinder(game)
                                }
                            )
                        }
                    }
                    .padding(24)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var emptyState: some View {
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if viewModel.games.isEmpty {
            ContentUnavailableView {
                Label("尚未检测到游戏", systemImage: "gamecontroller")
            } description: {
                Text("请确认 ROM 目录（当前：\(viewModel.paths.romsDirectory.path)）中已按 ES-DE 规范放入游戏文件，或先进入演示模式预览封面墙。")
            } actions: {
                HStack(spacing: 12) {
                    Button("演示模式预览") {
                        viewModel.loadDemoLibrary()
                    }
                    .buttonStyle(.borderedProminent)

                    SettingsLink {
                        Text("打开设置")
                    }
                    .buttonStyle(.bordered)
                }
            }
        } else {
            ContentUnavailableView(
                "当前分类暂无游戏",
                systemImage: "tray",
                description: Text("尝试切换左侧分类，或双击游戏添加到收藏。")
            )
        }
    }
}

private struct GameCoverTile: View {
    let game: GameEntry
    let isSelected: Bool
    let isRunning: Bool
    let onSelect: () -> Void
    let onLaunch: () -> Void
    let onToggleFavorite: () -> Void
    let onRevealInFinder: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                AsyncCoverImage(
                    url: game.media.primaryCoverURL,
                    title: game.name,
                    systemName: game.systemName,
                    cornerRadius: 10
                )
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .shadow(
                    color: .black.opacity(isHovered || isSelected ? 0.36 : 0.20),
                    radius: isHovered ? 12 : 6,
                    y: isHovered ? 6 : 3
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.white.opacity(isHovered ? 0.25 : 0.06),
                            lineWidth: isSelected ? 3 : 1
                        )
                )

                if game.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.yellow)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(8)
                }

                if isRunning {
                    Label("运行中", systemImage: "play.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.9), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(8)
                }
            }
            .scaleEffect(isHovered ? 1.025 : 1.0)
            .animation(.easeOut(duration: 0.16), value: isHovered)

            VStack(alignment: .leading, spacing: 2) {
                Text(game.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(game.systemName.uppercased())
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    if game.playCount > 0 {
                        Text("· \(game.playCount) 次")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            onSelect()
        }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onLaunch()
            }
        )
        .contextMenu {
            Button {
                onLaunch()
            } label: {
                Label("启动游戏", systemImage: "play.fill")
            }

            Button {
                onToggleFavorite()
            } label: {
                Label(
                    game.isFavorite ? "取消收藏" : "加入收藏",
                    systemImage: game.isFavorite ? "star.slash" : "star"
                )
            }

            Divider()

            Button {
                onRevealInFinder()
            } label: {
                Label("在 Finder 中显示 ROM", systemImage: "folder")
            }
        }
    }
}
