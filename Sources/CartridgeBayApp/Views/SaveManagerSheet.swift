import AppKit
import CartridgeBayCore
import SwiftUI

struct SaveManagerSheet: View {
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    var body: some View {
        let _ = viewModel.localizationRevision

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(CartridgeBayL10n.tr("saves.title", "存档管理与 iCloud 同步"))
                        .font(.title3.weight(.bold))
                    Text(CartridgeBayL10n.tr("saves.subtitle", "集中管理常用模拟器存档，支持时间戳快照备份或通过符号链接同步到 iCloud Drive / 任意云盘。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    let hasUnlinked = viewModel.saveStatuses.contains {
                        if case .linkedToCloud = $0.state { return false }
                        return true
                    }
                    Button {
                        viewModel.enableAllCloudSync()
                    } label: {
                        Label(CartridgeBayL10n.tr("saves.enableAllSync", "一键开启全部云同步"), systemImage: "icloud.and.arrow.up.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasUnlinked)

                    Button {
                        viewModel.backupAllSaves()
                    } label: {
                        Label(CartridgeBayL10n.tr("saves.backupAll", "全部快照备份"), systemImage: "externaldrive.badge.plus")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(18)

            Divider()

            HStack(spacing: 10) {
                Image(systemName: "icloud")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(CartridgeBayL10n.tr("saves.cloudRootLabel", "云同步根目录"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(viewModel.effectiveSaveCloudRoot.path)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if !viewModel.saveCloudRootOverride.isEmpty {
                    Button(CartridgeBayL10n.tr("saves.resetICloud", "恢复 iCloud 默认")) {
                        viewModel.saveCloudRootOverride = ""
                    }
                    .controlSize(.small)
                }
                Button(CartridgeBayL10n.tr("common.chooseFolder", "选择目录…")) {
                    chooseCloudRoot()
                }
                .controlSize(.small)
                Button(CartridgeBayL10n.tr("toolbar.refresh", "刷新")) {
                    viewModel.refreshSaveStatuses()
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            List {
                ForEach(viewModel.saveStatuses) { status in
                    saveRow(status)
                }
            }

            Divider()

            HStack {
                Text(CartridgeBayL10n.tr("saves.footerNote", "开启云同步时会自动合并新旧文件，并在冲突时保留副本至 .conflicts/ 目录，原目录保留 .pre-cloud-*.bak 备份。"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(CartridgeBayL10n.tr("common.done", "完成")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 760, height: 540)
        .task {
            viewModel.refreshSaveStatuses()
        }
    }

    private func saveRow(_ status: SaveLocationStatus) -> some View {
        HStack(spacing: 12) {
            stateIcon(status.state)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("\(status.location.emulatorName) — \(status.location.localizedCategoryTitle)")
                        .font(.callout.weight(.semibold))
                    stateBadge(status.state)
                }
                Text(status.localURL.path)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button {
                viewModel.revealSaveFolder(status)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(CartridgeBayL10n.tr("common.revealInFinder", "在 Finder 中显示"))

            switch status.state {
            case .linkedToCloud:
                Button(CartridgeBayL10n.tr("saves.unlink", "解除链接")) {
                    viewModel.disableCloudSync(for: status)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            case .localOnly, .missingLocal:
                Button(CartridgeBayL10n.tr("saves.enableSync", "开启云同步")) {
                    viewModel.enableCloudSync(for: status)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func stateIcon(_ state: SaveSyncLinkState) -> some View {
        switch state {
        case .linkedToCloud:
            Image(systemName: "checkmark.icloud.fill")
                .font(.title3)
                .foregroundStyle(.green)
        case .localOnly:
            Image(systemName: "internaldrive.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
        case .missingLocal:
            Image(systemName: "folder.badge.questionmark")
                .font(.title3)
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func stateBadge(_ state: SaveSyncLinkState) -> some View {
        switch state {
        case .linkedToCloud(_, let count, let bytes):
            Text(CartridgeBayL10n.fmt("saves.stateLinked", "已云同步 · %d 个文件（%@）", count, Self.byteFormatter.string(fromByteCount: bytes)))
                .font(.caption2)
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Color.green.opacity(0.14), in: Capsule())
        case .localOnly(let count, let bytes):
            Text(CartridgeBayL10n.fmt("saves.stateLocal", "仅本地 · %d 个文件（%@）", count, Self.byteFormatter.string(fromByteCount: bytes)))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary, in: Capsule())
        case .missingLocal:
            Text(CartridgeBayL10n.tr("saves.stateMissing", "尚未生成"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(.quaternary.opacity(0.6), in: Capsule())
        }
    }

    private func chooseCloudRoot() {
        let panel = NSOpenPanel()
        panel.title = CartridgeBayL10n.tr("saves.pickCloudTitle", "选择云盘存档同步目录（如 iCloud Drive / Dropbox）")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.saveCloudRootOverride = url.path
        }
    }
}
