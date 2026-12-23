import CartridgeBayCore
import SwiftUI

struct ROMImportSheet: View {
    let viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var items: [ImportItem]
    @State private var mode: ROMImportMode = .copy
    @State private var collisionPolicy: ROMCollisionPolicy = .skip

    init(viewModel: LibraryViewModel) {
        self.viewModel = viewModel
        _items = State(initialValue: viewModel.pendingImportItems)
    }

    private var importableCount: Int {
        items.filter(\.isActionable).count
    }

    var body: some View {
        let _ = viewModel.localizationRevision

        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(CartridgeBayL10n.tr("import.title", "导入 ROM 到 ES-DE 目录"))
                        .font(.title3.weight(.bold))
                    Text(CartridgeBayL10n.tr("import.subtitle", "系统已自动识别机种与关联文件（.cue/.bin、.m3u），请确认目标机种后导入。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(18)

            Divider()

            List {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    HStack(alignment: .center, spacing: 12) {
                        badge(for: item.classification)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.displayName)
                                    .font(.callout.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if !item.companionURLs.isEmpty {
                                    Text(CartridgeBayL10n.fmt("import.companions", "+%d 关联文件", item.companionURLs.count))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(.quaternary, in: Capsule())
                                }
                            }
                            Text(item.classification.reason)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let pkgKind = item.installablePackageKind {
                            Text(CartridgeBayL10n.fmt("package.installTarget", "安装至 %@", pkgKind.targetEmulatorLabel))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.blue)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.12), in: Capsule())
                        } else {
                            Picker(CartridgeBayL10n.tr("import.targetSystem", "目标机种"), selection: Binding(
                                get: { items[index].selectedSystemName ?? "" },
                                set: { newValue in
                                    items[index].selectedSystemName = newValue.isEmpty ? nil : newValue
                                }
                            )) {
                                Text(CartridgeBayL10n.tr("common.skip", "跳过")).tag("")
                                ForEach(viewModel.systems) { system in
                                    Text("\(system.fullName) (\(system.name))").tag(system.name)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 210)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Divider()

            HStack(spacing: 16) {
                Picker(CartridgeBayL10n.tr("import.modeLabel", "方式"), selection: $mode) {
                    ForEach(ROMImportMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 220)

                Picker(CartridgeBayL10n.tr("import.collisionLabel", "冲突"), selection: $collisionPolicy) {
                    ForEach(ROMCollisionPolicy.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 180)

                Spacer()

                Button(CartridgeBayL10n.tr("common.cancel", "取消")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    Task {
                        await viewModel.executeImport(
                            items: items,
                            mode: mode,
                            collisionPolicy: collisionPolicy
                        )
                    }
                } label: {
                    if viewModel.isImporting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text(CartridgeBayL10n.fmt("import.confirm", "导入 (%d)", importableCount))
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(importableCount == 0 || viewModel.isImporting)
            }
            .padding(16)
        }
        .frame(width: 720, height: 480)
    }

    @ViewBuilder
    private func badge(for classification: ClassificationResult) -> some View {
        switch classification {
        case .confident:
            Label(CartridgeBayL10n.tr("import.badge.confident", "已识别"), systemImage: "checkmark.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.green)
                .help(CartridgeBayL10n.tr("import.badge.confidentHelp", "已自动识别目标机种"))
        case .ambiguous:
            Label(CartridgeBayL10n.tr("import.badge.ambiguous", "需确认"), systemImage: "questionmark.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.orange)
                .help(CartridgeBayL10n.tr("import.badge.ambiguousHelp", "多个机种匹配，请手动确认"))
        case .installablePackage:
            Label(CartridgeBayL10n.tr("import.badge.package", "安装包"), systemImage: "shippingbox.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.blue)
                .help(CartridgeBayL10n.tr("import.badge.packageHelp", "将直接安装到对应模拟器（非 ROM 文件夹）"))
        case .unsupported:
            Label(CartridgeBayL10n.tr("import.badge.unsupported", "不支持"), systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.red)
                .help(CartridgeBayL10n.tr("import.badge.unsupportedHelp", "未匹配已配置机种，默认跳过"))
        }
    }
}
