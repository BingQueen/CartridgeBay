import AppKit
import CartridgeBayCore
import SwiftUI
import UniformTypeIdentifiers

struct GameEditorSheet: View {
    let game: GameEntry
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var scrapeTitle: String
    @State private var genre: String
    @State private var developer: String
    @State private var publisher: String
    @State private var players: String
    @State private var description: String
    @State private var isFavorite: Bool
    @State private var hasRating: Bool
    @State private var ratingOutOfTen: Double
    @State private var hasReleaseDate: Bool
    @State private var releaseDate: Date
    @State private var selectedCoverURL: URL?

    private static var genreSuggestions: [String] {
        [
            CartridgeBayL10n.tr("genre.action", "动作"),
            CartridgeBayL10n.tr("genre.adventure", "冒险"),
            CartridgeBayL10n.tr("genre.rpg", "角色扮演"),
            CartridgeBayL10n.tr("genre.shooter", "射击"),
            CartridgeBayL10n.tr("genre.fighting", "格斗"),
            CartridgeBayL10n.tr("genre.racing", "竞速"),
            CartridgeBayL10n.tr("genre.puzzle", "解谜"),
            CartridgeBayL10n.tr("genre.strategy", "策略"),
            CartridgeBayL10n.tr("genre.simulation", "模拟"),
            CartridgeBayL10n.tr("genre.sports", "体育"),
            CartridgeBayL10n.tr("genre.platformer", "平台跳跃")
        ]
    }

    init(game: GameEntry, viewModel: LibraryViewModel) {
        self.game = game
        self.viewModel = viewModel
        _name = State(initialValue: game.name)
        _scrapeTitle = State(initialValue: game.scrapeTitle ?? "")
        _genre = State(initialValue: game.genre ?? "")
        _developer = State(initialValue: game.developer ?? "")
        _publisher = State(initialValue: game.publisher ?? "")
        _players = State(initialValue: game.players ?? "")
        _description = State(initialValue: game.description ?? "")
        _isFavorite = State(initialValue: game.isFavorite)
        _hasRating = State(initialValue: game.rating != nil)
        _ratingOutOfTen = State(initialValue: (game.rating ?? 0.8) * 10.0)
        _hasReleaseDate = State(initialValue: game.releaseDate != nil)
        _releaseDate = State(initialValue: game.releaseDate ?? Date())
    }

    var body: some View {
        let _ = viewModel.localizationRevision

        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 8) {
                    AsyncCoverImage(
                        url: selectedCoverURL ?? game.media.primaryCoverURL,
                        title: name.isEmpty ? game.name : name,
                        systemName: game.systemName,
                        cornerRadius: 10
                    )
                    .frame(width: 112, height: 150)
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)

                    Button(CartridgeBayL10n.tr("editor.changeCover", "更换封面…")) {
                        pickCoverImage()
                    }
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(CartridgeBayL10n.tr("editor.title", "编辑游戏信息"))
                        .font(.title3.weight(.bold))
                    Text(game.relativePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(CartridgeBayL10n.tr("editor.subtitle", "修改将无损写回 ES-DE 的 gamelist.xml，自定义封面写入 downloaded_media。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                Spacer()
            }
            .padding(18)

            if let banner = viewModel.editorPromptBanner {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(banner)
                        .font(.caption)
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.orange.opacity(0.12))
                .overlay(alignment: .top) { Divider() }
            }

            Divider()

            Form {
                Section(CartridgeBayL10n.tr("editor.sectionBasic", "基本信息")) {
                    let filenameStem = game.romURL.deletingPathExtension().lastPathComponent
                    HStack(spacing: 8) {
                        TextField(CartridgeBayL10n.tr("editor.displayName", "显示名称（封面墙与大屏展示）"), text: $name)
                        Button {
                            name = filenameStem
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.callout)
                        }
                        .buttonStyle(.borderless)
                        .disabled(name == filenameStem)
                        .help(CartridgeBayL10n.tr("editor.resetToFilenameHelp", "将显示名称还原为 ROM 文件名"))
                    }
                    TextField(
                        CartridgeBayL10n.tr("editor.scrapeTitle", "刮削匹配名（英文/官方原名，留空自动识别）"),
                        text: $scrapeTitle
                    )
                    Text(CartridgeBayL10n.tr("editor.scrapeTitleHint", "显示名称与刮削匹配名独立存储：封面墙可保留中文名，同时用英文官方名精准刮削封面与元数据。"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField(CartridgeBayL10n.tr("editor.genre", "类型 / 分类"), text: $genre)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Self.genreSuggestions, id: \.self) { chip in
                                Button(chip) {
                                    genre = chip
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                    }

                    Toggle(CartridgeBayL10n.tr("context.favorite", "加入收藏"), isOn: $isFavorite)
                }

                Section(CartridgeBayL10n.tr("editor.sectionDetails", "详情与评分")) {
                    HStack {
                        Toggle(CartridgeBayL10n.tr("meta.rating", "评分"), isOn: $hasRating)
                            .frame(width: 80, alignment: .leading)
                        Slider(value: $ratingOutOfTen, in: 0...10, step: 0.5)
                            .disabled(!hasRating)
                        Text(hasRating ? String(format: "%.1f", ratingOutOfTen) : "—")
                            .font(.callout.monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                    }

                    HStack {
                        Toggle(CartridgeBayL10n.tr("meta.releaseDateShort", "发售日"), isOn: $hasReleaseDate)
                            .frame(width: 80, alignment: .leading)
                        DatePicker(CartridgeBayL10n.tr("meta.releaseDateShort", "发售日"), selection: $releaseDate, displayedComponents: .date)
                            .labelsHidden()
                            .disabled(!hasReleaseDate)
                        Spacer()
                    }

                    TextField(CartridgeBayL10n.tr("meta.developer", "开发商"), text: $developer)
                    TextField(CartridgeBayL10n.tr("meta.publisher", "发行商"), text: $publisher)
                    TextField(CartridgeBayL10n.tr("editor.playersPlaceholder", "玩家人数（如 1-2）"), text: $players)
                }

                Section(CartridgeBayL10n.tr("inspector.description", "简介")) {
                    TextEditor(text: $description)
                        .font(.callout)
                        .frame(minHeight: 88)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(CartridgeBayL10n.tr("common.cancel", "取消")) {
                    viewModel.editorPromptBanner = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                if !viewModel.isDemoMode {
                    Button(CartridgeBayL10n.tr("editor.saveAndRescrape", "保存并重新刮削")) {
                        save(andRescrape: true)
                    }
                    .buttonStyle(.bordered)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isESDERunning)
                }

                Button(CartridgeBayL10n.tr("common.save", "保存")) {
                    save(andRescrape: false)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 560, height: 610)
        .onDisappear {
            viewModel.editorPromptBanner = nil
        }
    }

    private func pickCoverImage() {
        let panel = NSOpenPanel()
        panel.title = CartridgeBayL10n.tr("editor.pickCoverTitle", "选择封面图片")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        if panel.runModal() == .OK, let url = panel.url {
            selectedCoverURL = url
        }
    }

    private func save(andRescrape: Bool) {
        let update = GameMetadataUpdate { update in
            update.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            update.scrapeTitle = scrapeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            update.description = description
            update.genre = genre
            update.developer = developer
            update.publisher = publisher
            update.players = players
            update.rating = hasRating ? (ratingOutOfTen / 10.0) : nil
            update.clearRating = !hasRating
            update.releaseDate = hasReleaseDate ? releaseDate : nil
            update.clearReleaseDate = !hasReleaseDate
            update.isFavorite = isFavorite
        }
        viewModel.editorPromptBanner = nil
        viewModel.saveGameEdits(for: game, update: update, newCoverImageURL: selectedCoverURL)
        let targetID = game.id
        dismiss()

        if andRescrape {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                if let refreshed = viewModel.games.first(where: { $0.id == targetID }) {
                    viewModel.scrapeGame(refreshed)
                }
            }
        }
    }
}
