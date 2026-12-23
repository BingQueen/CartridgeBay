import CartridgeBayCore
import SwiftUI
import UniformTypeIdentifiers

struct CoverWallView: View {
    @Bindable var viewModel: LibraryViewModel
    @State private var isDropTargeted = false

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: viewModel.coverScale, maximum: viewModel.coverScale + 44), spacing: 20)]
    }

    var body: some View {
        let _ = viewModel.localizationRevision

        Group {
            if viewModel.isLoading && viewModel.games.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                    Text(CartridgeBayL10n.tr("cover.scanning", "正在扫描 ES-DE 媒体库…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.filteredGames.isEmpty {
                emptyState
            } else {
                GeometryReader { geometry in
                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                                ForEach(viewModel.filteredGames) { game in
                                    GameCoverTile(
                                        game: game,
                                        isSelected: viewModel.selectedGameID == game.id,
                                        isRunning: viewModel.launchService.runningGameID == game.id,
                                        isMultiSelectMode: viewModel.isMultiSelectMode,
                                        isMultiSelected: viewModel.multiSelectedGameIDs.contains(game.id),
                                        onSelect: {
                                            if viewModel.isMultiSelectMode {
                                                viewModel.toggleMultiSelection(for: game.id)
                                            } else {
                                                viewModel.selectedGameID = game.id
                                            }
                                        },
                                        onLaunch: {
                                            if viewModel.isMultiSelectMode {
                                                viewModel.toggleMultiSelection(for: game.id)
                                            } else {
                                                viewModel.selectedGameID = game.id
                                                viewModel.launchGame(game)
                                            }
                                        },
                                        onToggleFavorite: {
                                            viewModel.toggleFavorite(for: game)
                                        },
                                        onEdit: {
                                            viewModel.editingGame = game
                                        },
                                        onScrape: {
                                            viewModel.scrapeGame(game)
                                        },
                                        onRevealInFinder: {
                                            viewModel.revealInFinder(game)
                                        },
                                        onDelete: {
                                            viewModel.requestDeleteGames([game])
                                        }
                                    )
                                    .id(game.id)
                                }
                            }
                            .padding(24)
                        }
                        .onChange(of: viewModel.selectedGameID) { _, newID in
                            guard let newID else { return }
                            withAnimation(.easeOut(duration: 0.16)) {
                                scrollProxy.scrollTo(newID, anchor: .center)
                            }
                        }
                    }
                    .onAppear {
                        updateColumnCount(for: geometry.size.width)
                    }
                    .onChange(of: geometry.size.width) { _, newWidth in
                        updateColumnCount(for: newWidth)
                    }
                    .onChange(of: viewModel.coverScale) { _, _ in
                        updateColumnCount(for: geometry.size.width)
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress(.leftArrow) {
                    viewModel.navigateSelection(.left)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    viewModel.navigateSelection(.right)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    viewModel.navigateSelection(.up)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    viewModel.navigateSelection(.down)
                    return .handled
                }
                .onKeyPress(.return) {
                    viewModel.launchSelectedGame()
                    return .handled
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    private func updateColumnCount(for containerWidth: CGFloat) {
        let usableWidth = max(1, containerWidth - 48)
        let spacing: CGFloat = 20
        let count = Int((usableWidth + spacing) / (viewModel.coverScale + spacing))
        viewModel.coverGridColumnCount = max(1, count)
    }

    private var dropOverlay: some View {
        ZStack {
            Color.accentColor.opacity(0.10)
            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.accentColor)
                Text(CartridgeBayL10n.tr("cover.dropTitle", "松开以导入 ROM"))
                    .font(.title2.weight(.bold))
                Text(CartridgeBayL10n.tr("cover.dropSubtitle", "支持单文件、多文件、文件夹以及 .cue/.bin、.m3u"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            )
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                let resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let nsURL = item as? NSURL {
                    resolved = nsURL as URL
                } else {
                    resolved = nil
                }
                if let resolved {
                    lock.lock()
                    urls.append(resolved)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            lock.lock()
            let finalURLs = urls
            lock.unlock()
            guard !finalURLs.isEmpty else { return }
            Task { @MainActor in
                viewModel.prepareImport(from: finalURLs)
            }
        }
        return true
    }

    @ViewBuilder
    private var emptyState: some View {
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: viewModel.searchText)
        } else if viewModel.games.isEmpty {
            ContentUnavailableView {
                Label(CartridgeBayL10n.tr("cover.emptyTitle", "尚未检测到游戏"), systemImage: "gamecontroller")
            } description: {
                Text(CartridgeBayL10n.fmt("cover.emptyDesc", "请确认 ROM 目录（当前：%@）中已按 ES-DE 规范放入游戏文件，或先进入演示模式预览封面墙。", viewModel.paths.romsDirectory.path))
            } actions: {
                HStack(spacing: 12) {
                    Button(CartridgeBayL10n.tr("cover.demoButton", "演示模式预览")) {
                        viewModel.loadDemoLibrary()
                    }
                    .buttonStyle(.borderedProminent)

                    SettingsLink {
                        Text(CartridgeBayL10n.tr("cover.openSettings", "打开设置"))
                    }
                    .buttonStyle(.bordered)
                }
            }
        } else {
            ContentUnavailableView(
                CartridgeBayL10n.tr("cover.categoryEmptyTitle", "当前分类暂无游戏"),
                systemImage: "tray",
                description: Text(CartridgeBayL10n.tr("cover.categoryEmptyDesc", "尝试切换左侧分类，或双击游戏添加到收藏。"))
            )
        }
    }
}

private struct GameCoverTile: View {
    let game: GameEntry
    let isSelected: Bool
    let isRunning: Bool
    let isMultiSelectMode: Bool
    let isMultiSelected: Bool
    let onSelect: () -> Void
    let onLaunch: () -> Void
    let onToggleFavorite: () -> Void
    let onEdit: () -> Void
    let onScrape: () -> Void
    let onRevealInFinder: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var isHighlighted: Bool {
        isMultiSelectMode ? isMultiSelected : isSelected
    }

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
                    color: .black.opacity(isHovered || isHighlighted ? 0.36 : 0.20),
                    radius: isHovered ? 12 : 6,
                    y: isHovered ? 6 : 3
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isHighlighted ? Color.accentColor : Color.white.opacity(isHovered ? 0.25 : 0.06),
                            lineWidth: isHighlighted ? 3 : 1
                        )
                )

                if isMultiSelectMode {
                    Image(systemName: isMultiSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isMultiSelected ? Color.accentColor : Color.white)
                        .padding(4)
                        .background(.ultraThinMaterial, in: Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(8)
                }

                if game.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.yellow)
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(8)
                }

                if isRunning {
                    Label(CartridgeBayL10n.tr("cover.runningBadge", "运行中"), systemImage: "play.fill")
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
                        Text(CartridgeBayL10n.fmt("cover.playCountShort", "· %d 次", game.playCount))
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
                Label(CartridgeBayL10n.tr("context.launch", "启动游戏"), systemImage: "play.fill")
            }

            Button {
                onToggleFavorite()
            } label: {
                Label(
                    game.isFavorite
                        ? CartridgeBayL10n.tr("context.unfavorite", "取消收藏")
                        : CartridgeBayL10n.tr("context.favorite", "加入收藏"),
                    systemImage: game.isFavorite ? "star.slash" : "star"
                )
            }

            Button {
                onEdit()
            } label: {
                Label(CartridgeBayL10n.tr("context.edit", "编辑游戏信息…"), systemImage: "pencil")
            }

            Button {
                onScrape()
            } label: {
                Label(CartridgeBayL10n.tr("context.scrape", "刮削封面与信息"), systemImage: "sparkles")
            }

            Divider()

            Button {
                onRevealInFinder()
            } label: {
                Label(CartridgeBayL10n.tr("context.revealROM", "在 Finder 中显示 ROM"), systemImage: "folder")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label(CartridgeBayL10n.tr("context.deleteGame", "移入废纸篓…"), systemImage: "trash")
            }
        }
    }
}
