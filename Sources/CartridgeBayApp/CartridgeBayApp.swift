import SwiftUI
import CartridgeBayCore

@main
struct CartridgeBayApp: App {
    @State private var viewModel = LibraryViewModel()

    private var libraryMenuTitle: String {
        _ = viewModel.localizationRevision
        return CartridgeBayL10n.tr("menu.library", "媒体库")
    }

    var body: some Scene {
        Window("CartridgeBay", id: "main") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 940, minHeight: 620)
        }
        .defaultSize(width: 1220, height: 780)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(CartridgeBayL10n.tr("menu.setupWizard", "启动向导…")) {
                    viewModel.presentSetupWizard()
                }
                Button(CartridgeBayL10n.tr("menu.checkUpdates", "检查应用更新…")) {
                    Task {
                        await viewModel.checkForAppUpdates(userInitiated: true)
                    }
                }
            }

            CommandMenu(libraryMenuTitle) {
                Button(CartridgeBayL10n.tr("menu.importROM", "导入 ROM…")) {
                    viewModel.presentImportPicker()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button(CartridgeBayL10n.tr("menu.installPackage", "安装 DLC / 补丁 / CIA 包…")) {
                    viewModel.presentPackageInstallPicker()
                }

                Button(CartridgeBayL10n.tr("menu.editGame", "编辑选中游戏…")) {
                    if let selected = viewModel.selectedGame {
                        viewModel.editingGame = selected
                    }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.selectedGame == nil || viewModel.isESDERunning)

                Button(CartridgeBayL10n.tr("menu.deleteGame", "删除选中游戏…")) {
                    if viewModel.isMultiSelectMode && !viewModel.multiSelectedGameIDs.isEmpty {
                        viewModel.requestDeleteSelectedMultiGames()
                    } else if let selected = viewModel.selectedGame {
                        viewModel.requestDeleteGames([selected])
                    }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled((viewModel.selectedGame == nil && viewModel.multiSelectedGameIDs.isEmpty) || viewModel.isESDERunning)

                Button(CartridgeBayL10n.tr("menu.scrapeMissing", "刮削缺失封面")) {
                    viewModel.scrapeMissingCoversInCurrentView()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(viewModel.isESDERunning || viewModel.isDemoMode)

                Button(CartridgeBayL10n.tr("menu.emulatorCenter", "模拟器与配置中心…")) {
                    viewModel.openEmulatorManager()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button(CartridgeBayL10n.tr("menu.saveManager", "存档与云同步…")) {
                    viewModel.openSaveManager()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                Button(CartridgeBayL10n.tr("menu.rescan", "重新扫描媒体库")) {
                    Task {
                        await viewModel.loadLibrary()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button(CartridgeBayL10n.tr("menu.demoMode", "演示模式预览")) {
                    viewModel.loadDemoLibrary()
                }

                Divider()

                Button(CartridgeBayL10n.tr("menu.bigPicture", "进入大屏模式 (ES-DE)")) {
                    viewModel.launchBigPicture()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            }

            CommandGroup(after: .sidebar) {
                Button(
                    viewModel.isInspectorPresented
                        ? CartridgeBayL10n.tr("menu.hideInspector", "隐藏详情栏")
                        : CartridgeBayL10n.tr("menu.showInspector", "显示详情栏")
                ) {
                    viewModel.isInspectorPresented.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView(viewModel: viewModel)
        }
    }
}
