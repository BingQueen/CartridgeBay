import AppKit
import RetroMacCore
import SwiftUI
import UniformTypeIdentifiers

struct GameEditorSheet: View {
    let game: GameEntry
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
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

    private static let genreSuggestions = [
        "动作", "冒险", "角色扮演", "射击", "格斗", "竞速", "解谜", "策略", "模拟", "体育", "平台跳跃"
    ]

    init(game: GameEntry, viewModel: LibraryViewModel) {
        self.game = game
        self.viewModel = viewModel
        _name = State(initialValue: game.name)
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

                    Button("更换封面…") {
                        pickCoverImage()
                    }
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("编辑游戏信息")
                        .font(.title3.weight(.bold))
                    Text(game.relativePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text("修改将无损写回 ES-DE 的 gamelist.xml，自定义封面写入 downloaded_media。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                Spacer()
            }
            .padding(18)

            Divider()

            Form {
                Section("基本信息") {
                    TextField("显示名称（支持中文）", text: $name)
                    TextField("类型 / 分类", text: $genre)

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

                    Toggle("加入收藏", isOn: $isFavorite)
                }

                Section("详情与评分") {
                    HStack {
                        Toggle("评分", isOn: $hasRating)
                            .frame(width: 80, alignment: .leading)
                        Slider(value: $ratingOutOfTen, in: 0...10, step: 0.5)
                            .disabled(!hasRating)
                        Text(hasRating ? String(format: "%.1f", ratingOutOfTen) : "—")
                            .font(.callout.monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                    }

                    HStack {
                        Toggle("发售日", isOn: $hasReleaseDate)
                            .frame(width: 80, alignment: .leading)
                        DatePicker("发售日", selection: $releaseDate, displayedComponents: .date)
                            .labelsHidden()
                            .disabled(!hasReleaseDate)
                        Spacer()
                    }

                    TextField("开发商", text: $developer)
                    TextField("发行商", text: $publisher)
                    TextField("玩家人数（如 1-2）", text: $players)
                }

                Section("简介") {
                    TextEditor(text: $description)
                        .font(.callout)
                        .frame(minHeight: 88)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 560, height: 610)
    }

    private func pickCoverImage() {
        let panel = NSOpenPanel()
        panel.title = "选择封面图片"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.png, .jpeg, .webP]
        if panel.runModal() == .OK, let url = panel.url {
            selectedCoverURL = url
        }
    }

    private func save() {
        let update = GameMetadataUpdate { update in
            update.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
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
        viewModel.saveGameEdits(for: game, update: update, newCoverImageURL: selectedCoverURL)
        dismiss()
    }
}
