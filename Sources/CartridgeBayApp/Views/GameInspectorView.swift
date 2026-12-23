import CartridgeBayCore
import SwiftUI

struct GameInspectorView: View {
    @Bindable var viewModel: LibraryViewModel

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    var body: some View {
        let _ = viewModel.localizationRevision
        let _ = viewModel.configSyncRevision

        if let game = viewModel.selectedGame {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    AsyncCoverImage(
                        url: game.media.previewURL,
                        title: game.name,
                        systemName: game.systemName,
                        cornerRadius: 12
                    )
                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 4)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(systemTitle(for: game))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())

                            if let rating = game.rating, rating > 0 {
                                Label(String(format: "%.1f", rating * 10), systemImage: "star.fill")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text(game.name)
                            .font(.title3.weight(.bold))
                            .textSelection(.enabled)

                        if let scrapeTitle = game.scrapeTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !scrapeTitle.isEmpty,
                           scrapeTitle != game.name {
                            Label(scrapeTitle, systemImage: "tag")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }

                    HStack(spacing: 10) {
                        Button {
                            viewModel.launchGame(game)
                        } label: {
                            Label(
                                viewModel.launchService.runningGameID == game.id
                                    ? CartridgeBayL10n.tr("inspector.running", "运行中…")
                                    : CartridgeBayL10n.tr("inspector.launch", "启动游戏"),
                                systemImage: "play.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(viewModel.isESDERunning || viewModel.launchService.runningGameID == game.id)

                        Button {
                            viewModel.toggleFavorite(for: game)
                        } label: {
                            Image(systemName: game.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(game.isFavorite ? .yellow : .primary)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(viewModel.isESDERunning)
                        .help(game.isFavorite ? CartridgeBayL10n.tr("context.unfavorite", "取消收藏") : CartridgeBayL10n.tr("context.favorite", "加入收藏"))
                    }

                    HStack(spacing: 8) {
                        Button {
                            viewModel.editingGame = game
                        } label: {
                            Label(CartridgeBayL10n.tr("inspector.editInfo", "编辑信息"), systemImage: "pencil")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isESDERunning)

                        Button {
                            viewModel.scrapeGame(game)
                        } label: {
                            if viewModel.scrapeCurrentGameID == game.id && viewModel.isScraping {
                                ProgressView()
                                    .controlSize(.small)
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label(CartridgeBayL10n.tr("inspector.scrapeCover", "刮削封面"), systemImage: "sparkles")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isESDERunning || viewModel.isDemoMode)

                        Button(role: .destructive) {
                            viewModel.requestDeleteGames([game])
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isESDERunning)
                        .help(CartridgeBayL10n.tr("context.deleteGame", "移入废纸篓…"))
                    }

                    if viewModel.isESDERunning {
                        Label(CartridgeBayL10n.tr("inspector.lockedNotice", "ES-DE 正在运行，元数据暂时锁定为只读。"), systemImage: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    statsRow(for: game)

                    if let system = viewModel.system(named: game.systemName), system.commands.count > 1 {
                        emulatorPicker(for: game, system: system)
                    }

                    if let target = viewModel.activeCoreTarget(for: game) {
                        coreGraphicsSection(for: game, target: target)
                    }

                    if let description = game.description, !description.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(CartridgeBayL10n.tr("inspector.description", "简介"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(description)
                                .font(.callout)
                                .foregroundStyle(.primary.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    metadataSection(for: game)

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Text(CartridgeBayL10n.tr("inspector.romFile", "ROM 文件"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(game.relativePath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                        Button {
                            viewModel.revealInFinder(game)
                        } label: {
                            Label(CartridgeBayL10n.tr("common.revealInFinder", "在 Finder 中显示"), systemImage: "folder")
                                .font(.caption)
                        }
                        .buttonStyle(.link)
                    }
                }
                .padding(18)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "sidebar.right")
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
                Text(CartridgeBayL10n.tr("inspector.emptySelection", "选择一款游戏查看详情"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func statsRow(for game: GameEntry) -> some View {
        HStack(spacing: 10) {
            statCard(title: CartridgeBayL10n.tr("inspector.playCount", "游玩次数"), value: "\(game.playCount)")
            statCard(title: CartridgeBayL10n.tr("inspector.playTime", "累计时长"), value: formattedPlayTime(minutes: game.gameTimeMinutes))
            statCard(
                title: CartridgeBayL10n.tr("inspector.lastPlayed", "最近游玩"),
                value: game.lastPlayed.map { Self.dateFormatter.string(from: $0) } ?? CartridgeBayL10n.tr("inspector.neverPlayed", "未游玩")
            )
        }
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func emulatorPicker(for game: GameEntry, system: GameSystem) -> some View {
        let isUsingDefault = (game.altEmulator ?? "").isEmpty
        let activeCommand = system.defaultCommand(preferredLabel: game.altEmulator)
        let retroArchCommands = system.commands.filter(\.isRetroArchCore)
        let standaloneCommands = system.commands.filter { !$0.isRetroArchCore }

        return VStack(alignment: .leading, spacing: 6) {
            Text(CartridgeBayL10n.tr("inspector.altEmulator", "指定模拟器"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Menu {
                Button {
                    viewModel.setAltEmulator(nil, for: game)
                } label: {
                    HStack {
                        Text(CartridgeBayL10n.fmt(
                            "inspector.defaultEmulator",
                            "默认（%@）",
                            system.commands.first?.label ?? CartridgeBayL10n.tr("common.auto", "自动")
                        ))
                        if isUsingDefault {
                            Image(systemName: "checkmark")
                        }
                    }
                }

                if !retroArchCommands.isEmpty {
                    Section(CartridgeBayL10n.tr("emulator.source.retroarch", "RetroArch 核心")) {
                        ForEach(retroArchCommands) { command in
                            Button {
                                viewModel.setAltEmulator(command.label, for: game)
                            } label: {
                                HStack {
                                    Text(command.label)
                                    if !isUsingDefault && game.altEmulator == command.label {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }

                if !standaloneCommands.isEmpty {
                    Section(CartridgeBayL10n.tr("emulator.source.standalone", "独立模拟器")) {
                        ForEach(standaloneCommands) { command in
                            Button {
                                viewModel.setAltEmulator(command.label, for: game)
                            } label: {
                                HStack {
                                    Text(command.label)
                                    if !isUsingDefault && game.altEmulator == command.label {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(activeCommand?.label ?? CartridgeBayL10n.tr("common.auto", "自动"))
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if isUsingDefault {
                        Text(CartridgeBayL10n.tr("inspector.badge.default", "默认"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }

                    if let activeCommand {
                        let badgeColor: Color = activeCommand.isRetroArchCore ? .indigo : .teal
                        Text(activeCommand.sourceBadgeTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(badgeColor.opacity(0.14), in: Capsule())
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.8)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .disabled(viewModel.isESDERunning)
        }
    }

    private func coreGraphicsSection(for game: GameEntry, target: EmulatorCoreTarget) -> some View {
        let profile = viewModel.effectiveGraphicsProfile(for: game, target: target)
        let isCustomized = viewModel.hasCustomGraphicsOverride(for: game, target: target)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(CartridgeBayL10n.tr("inspector.coreSettings.title", "核心画质设置"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if isCustomized {
                    Text(CartridgeBayL10n.tr("inspector.coreSettings.customized", "已自定义"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                }
            }

            Button {
                viewModel.coreSettingsGame = game
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.callout)
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.displayName)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("\(profile.internalResolutionScale.title) · \(profile.aspectRatio.title)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isESDERunning)
        }
    }

    private func metadataSection(for game: GameEntry) -> some View {
        let candidates: [(String, String?)] = [
            (CartridgeBayL10n.tr("meta.developer", "开发商"), game.developer),
            (CartridgeBayL10n.tr("meta.publisher", "发行商"), game.publisher),
            (CartridgeBayL10n.tr("meta.genre", "类型"), game.genre),
            (CartridgeBayL10n.tr("meta.players", "玩家人数"), game.players),
            (CartridgeBayL10n.tr("meta.releaseDate", "发售日期"), game.releaseDate.map { Self.dateFormatter.string(from: $0) })
        ]
        let rows: [(String, String)] = candidates.compactMap { key, value in
            guard let value, !value.isEmpty else { return nil }
            return (key, value)
        }

        return Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(CartridgeBayL10n.tr("inspector.gameInfo", "游戏信息"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                        ForEach(rows, id: \.0) { row in
                            GridRow {
                                Text(row.0)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(row.1)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
    }

    private func systemTitle(for game: GameEntry) -> String {
        viewModel.system(named: game.systemName)?.fullName ?? game.systemName.uppercased()
    }

    private func formattedPlayTime(minutes: Int) -> String {
        if minutes <= 0 {
            return "—"
        }
        if minutes < 60 {
            return CartridgeBayL10n.fmt("time.minutes", "%d 分钟", minutes)
        }
        let hours = minutes / 60
        let remaining = minutes % 60
        return remaining == 0
            ? CartridgeBayL10n.fmt("time.hours", "%d 小时", hours)
            : CartridgeBayL10n.fmt("time.hoursMinutes", "%d 小时 %d 分", hours, remaining)
    }
}

struct CoreGraphicsSettingsSheet: View {
    let game: GameEntry
    @Bindable var viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var draftProfile: EmulatorPresetProfile
    @State private var perGameScope: Bool

    init(game: GameEntry, viewModel: LibraryViewModel) {
        self.game = game
        self.viewModel = viewModel
        let target = viewModel.activeCoreTarget(for: game)
        let hasGameOverride = viewModel.coreOverrideStore.gameOverrides[game.id] != nil
        _perGameScope = State(initialValue: hasGameOverride)
        if let target {
            _draftProfile = State(initialValue: viewModel.effectiveGraphicsProfile(for: game, target: target))
        } else {
            _draftProfile = State(initialValue: viewModel.emulatorPresetProfile)
        }
    }

    var body: some View {
        let _ = viewModel.localizationRevision
        let target = viewModel.activeCoreTarget(for: game)

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CartridgeBayL10n.tr("coreSettings.title", "单个核心 / 游戏画质设置"))
                        .font(.headline)
                    Text("\(game.name) · \(target?.displayName ?? game.systemName.uppercased())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.bar)

            Divider()

            if let target {
                Form {
                    if target.isRetroArchCore {
                        Section(CartridgeBayL10n.tr("coreSettings.scope.title", "生效范围")) {
                            Picker(CartridgeBayL10n.tr("coreSettings.scope.label", "应用于"), selection: $perGameScope) {
                                Text(CartridgeBayL10n.fmt("coreSettings.scope.core", "整个 %@ 核心", target.displayName))
                                    .tag(false)
                                Text(CartridgeBayL10n.tr("coreSettings.scope.game", "仅当前游戏"))
                                    .tag(true)
                            }
                            .pickerStyle(.segmented)
                        }
                    }

                    Section(CartridgeBayL10n.tr("settings.graphics.quickTiers", "快捷画质预设（一键套用）")) {
                        HStack(spacing: 8) {
                            ForEach(GraphicsQualityTier.allCases) { tier in
                                let isSelected = draftProfile.matchingTier == tier
                                Button {
                                    draftProfile = tier.profile
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 4) {
                                            Image(systemName: tier.systemImage)
                                                .font(.caption)
                                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                            Text(tier.title)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.primary)
                                        }
                                        Text(tier.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(
                                        isSelected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Section(CartridgeBayL10n.tr("coreSettings.sectionParams", "画质与输入参数")) {
                        Toggle(CartridgeBayL10n.tr("preset.fullscreen", "启动即全屏"), isOn: $draftProfile.launchFullscreen)
                        if !target.isRetroArchCore {
                            Picker(CartridgeBayL10n.tr("preset.resolution", "内渲染分辨率"), selection: $draftProfile.internalResolutionScale) {
                                ForEach(ResolutionScalePreset.allCases) { scale in
                                    Text(scale.title).tag(scale)
                                }
                            }
                        }
                        Picker(CartridgeBayL10n.tr("preset.aspect", "画面比例"), selection: $draftProfile.aspectRatio) {
                            ForEach(AspectRatioPreset.allCases) { ratio in
                                Text(ratio.title).tag(ratio)
                            }
                        }
                        Toggle(CartridgeBayL10n.tr("preset.integerScaling", "整数像素缩放（2D 像素更锐利）"), isOn: $draftProfile.integerScaling)
                        Toggle(CartridgeBayL10n.tr("preset.vsync", "开启垂直同步 (VSync)"), isOn: $draftProfile.vsyncEnabled)
                        Toggle(CartridgeBayL10n.tr("preset.controllerAuto", "自动配置手柄 (SDL2)"), isOn: $draftProfile.controllerAutoConfig)
                    }

                    Section {
                        if target.isRetroArchCore {
                            Label(
                                CartridgeBayL10n.tr(
                                    "coreSettings.note.retroarch",
                                    "通过 RetroArch 的 --appendconfig 独立覆写文件生效，不会破坏全局 retroarch.cfg。"
                                ),
                                systemImage: "info.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else if target.supportsConfigSync {
                            Label(
                                CartridgeBayL10n.fmt(
                                    "coreSettings.note.standalone",
                                    "保存后将直接同步到 %@ 的配置文件，并在首次修改时自动创建 .cartridgebay.bak 备份。",
                                    target.displayName
                                ),
                                systemImage: "info.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else {
                            Label(
                                CartridgeBayL10n.tr(
                                    "coreSettings.note.manual",
                                    "当前模拟器暂不支持自动写入画质配置，设置将保存在 CartridgeBay 中供参考。"
                                ),
                                systemImage: "exclamationmark.triangle"
                            )
                            .font(.caption)
                            .foregroundStyle(.orange)
                        }
                    }
                }
                .formStyle(.grouped)
                .onChange(of: perGameScope) { _, isPerGame in
                    if isPerGame, let existing = viewModel.coreOverrideStore.gameOverrides[game.id] {
                        draftProfile = existing
                    } else if !isPerGame, let existing = viewModel.coreOverrideStore.coreOverrides[target.id] {
                        draftProfile = existing
                    }
                }

                Divider()

                HStack {
                    if viewModel.hasCustomGraphicsOverride(for: game, target: target) {
                        Button(CartridgeBayL10n.tr("coreSettings.resetToGlobal", "恢复全局默认")) {
                            viewModel.clearCoreOverride(target: target, game: game, perGameScope: perGameScope)
                            dismiss()
                        }
                    }

                    Spacer()

                    Button(CartridgeBayL10n.tr("common.cancel", "取消")) {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)

                    Button(CartridgeBayL10n.tr("coreSettings.saveAndApply", "保存并应用")) {
                        viewModel.applyCoreOverride(
                            profile: draftProfile,
                            target: target,
                            game: game,
                            perGameScope: perGameScope
                        )
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .frame(width: 560, height: 500)
    }
}
