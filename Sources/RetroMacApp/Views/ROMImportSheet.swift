import RetroMacCore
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
        items.filter { $0.selectedSystemName != nil }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("导入 ROM 到 ES-DE 目录")
                        .font(.title3.weight(.bold))
                    Text("系统已自动识别机种与关联文件（.cue/.bin、.m3u），请确认目标机种后导入。")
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
                                    Text("+\(item.companionURLs.count) 关联文件")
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

                        Picker("目标机种", selection: Binding(
                            get: { items[index].selectedSystemName ?? "" },
                            set: { newValue in
                                items[index].selectedSystemName = newValue.isEmpty ? nil : newValue
                            }
                        )) {
                            Text("跳过").tag("")
                            ForEach(viewModel.systems) { system in
                                Text("\(system.fullName) (\(system.name))").tag(system.name)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 210)
                    }
                    .padding(.vertical, 4)
                }
            }

            Divider()

            HStack(spacing: 16) {
                Picker("方式", selection: $mode) {
                    ForEach(ROMImportMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 220)

                Picker("冲突", selection: $collisionPolicy) {
                    ForEach(ROMCollisionPolicy.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 180)

                Spacer()

                Button("取消") {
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
                        Text("导入 (\(importableCount))")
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
            Label("已识别", systemImage: "checkmark.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.green)
                .help("已自动识别目标机种")
        case .ambiguous:
            Label("需确认", systemImage: "questionmark.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.orange)
                .help("多个机种匹配，请手动确认")
        case .unsupported:
            Label("不支持", systemImage: "exclamationmark.triangle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(.red)
                .help("未匹配已配置机种，默认跳过")
        }
    }
}
