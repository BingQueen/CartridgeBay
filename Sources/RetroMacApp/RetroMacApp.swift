import SwiftUI

@main
struct RetroMacApp: App {
    @State private var viewModel = LibraryViewModel()

    var body: some Scene {
        WindowGroup("RetroMac") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 940, minHeight: 620)
        }
        .defaultSize(width: 1220, height: 780)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查应用更新…") {
                    Task {
                        await viewModel.checkForAppUpdates(userInitiated: true)
                    }
                }
            }

            CommandMenu("媒体库") {
                Button("导入 ROM…") {
                    viewModel.presentImportPicker()
                }
                .keyboardShortcut("i", modifiers: .command)

                Button("编辑选中游戏…") {
                    if let selected = viewModel.selectedGame {
                        viewModel.editingGame = selected
                    }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.selectedGame == nil || viewModel.isESDERunning)

                Button("刮削缺失封面") {
                    viewModel.scrapeMissingCoversInCurrentView()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(viewModel.isESDERunning || viewModel.isDemoMode)

                Button("模拟器与配置中心…") {
                    viewModel.openEmulatorManager()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])

                Button("存档与云同步…") {
                    viewModel.openSaveManager()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                Button("重新扫描媒体库") {
                    Task {
                        await viewModel.loadLibrary()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("演示模式预览") {
                    viewModel.loadDemoLibrary()
                }

                Divider()

                Button("进入大屏模式 (ES-DE)") {
                    viewModel.launchBigPicture()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            }

            CommandGroup(after: .sidebar) {
                Button(viewModel.isInspectorPresented ? "隐藏详情栏" : "显示详情栏") {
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
