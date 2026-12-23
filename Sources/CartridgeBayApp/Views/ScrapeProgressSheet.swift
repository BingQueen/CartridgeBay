import CartridgeBayCore
import SwiftUI

struct ScrapeProgressSheet: View {
    @Bindable var viewModel: LibraryViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let _ = viewModel.localizationRevision

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        viewModel.isScraping
                            ? CartridgeBayL10n.tr("scrape.inProgress", "正在刮削封面与信息…")
                            : CartridgeBayL10n.tr("scrape.done", "刮削完成")
                    )
                        .font(.title3.weight(.bold))
                    Text(
                        CartridgeBayL10n.fmt(
                            "scrape.subtitle",
                            "来源：%@ · 语言：%@",
                            viewModel.scraperConfig.provider.title,
                            viewModel.scraperConfig.languagePreference.title
                        )
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if viewModel.isScraping {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                ProgressView(
                    value: Double(viewModel.scrapeProgressCurrent),
                    total: max(1.0, Double(viewModel.scrapeProgressTotal))
                )
                HStack {
                    Text(
                        viewModel.isScraping
                            ? CartridgeBayL10n.fmt("scrape.current", "正在处理：%@", viewModel.scrapeCurrentGameName)
                            : CartridgeBayL10n.tr("scrape.allDone", "所有任务已结束")
                    )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(viewModel.scrapeProgressCurrent) / \(viewModel.scrapeProgressTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(viewModel.scrapeLog.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.caption.monospaced())
                                .foregroundStyle(logColor(for: line))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(10)
                }
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onChange(of: viewModel.scrapeLog.count) { _, newCount in
                    if newCount > 0 {
                        proxy.scrollTo(newCount - 1, anchor: .bottom)
                    }
                }
            }
            .frame(minHeight: 190)

            HStack {
                Spacer()
                if viewModel.isScraping {
                    Button(CartridgeBayL10n.tr("common.stop", "停止")) {
                        viewModel.cancelScraping()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button(CartridgeBayL10n.tr("common.done", "完成")) {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 520, height: 370)
    }

    private func logColor(for line: String) -> Color {
        if line.hasPrefix("✗") {
            return .red
        }
        if line.hasPrefix("✓") {
            return .primary
        }
        return .secondary
    }
}
