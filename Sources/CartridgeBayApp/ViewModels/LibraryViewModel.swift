import AppKit
import Foundation
import Observation
import CartridgeBayCore
import UniformTypeIdentifiers

enum SidebarFilter: Hashable, Identifiable {
    case allGames
    case favorites
    case recentlyPlayed
    case system(String)

    var id: String {
        switch self {
        case .allGames:
            return "all"
        case .favorites:
            return "favorites"
        case .recentlyPlayed:
            return "recent"
        case .system(let name):
            return "system:\(name)"
        }
    }
}

enum GameSortOrder: String, CaseIterable, Identifiable {
    case name
    case lastPlayed
    case playCount
    case rating

    var id: String { rawValue }

    var title: String {
        switch self {
        case .name:
            return CartridgeBayL10n.tr("sort.name", "名称")
        case .lastPlayed:
            return CartridgeBayL10n.tr("sort.lastPlayed", "最近游玩")
        case .playCount:
            return CartridgeBayL10n.tr("sort.playCount", "游玩次数")
        case .rating:
            return CartridgeBayL10n.tr("sort.rating", "评分")
        }
    }
}

@MainActor
@Observable
final class LibraryViewModel {
    private enum DefaultsKey {
        static let hasCompletedSetup = "cartridgebay.setup.completed"
        static let storageMode = "cartridgebay.storage.mode"
        static let portableRootPath = "cartridgebay.paths.portableRoot"
        static let esdeDataPath = "cartridgebay.paths.esdeData"
        static let romsPath = "cartridgebay.paths.romsOverride"
        static let mediaPath = "cartridgebay.paths.mediaOverride"
        static let esdeAppPath = "cartridgebay.paths.esdeApp"
        static let emulatorsPath = "cartridgebay.paths.emulatorsOverride"
        static let biosPath = "cartridgebay.paths.biosOverride"
        static let coverScale = "cartridgebay.ui.coverScale"
        static let sortOrder = "cartridgebay.ui.sortOrder"
        static let autoCheckUpdates = "cartridgebay.updates.autoCheck"
        static let saveCloudRoot = "cartridgebay.saves.cloudRootOverride"
        static let appLanguage = "cartridgebay.ui.language"
    }

    var localizationRevision: Int = 0
    var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: DefaultsKey.appLanguage)
            CartridgeBayL10n.shared.language = appLanguage
            localizationRevision += 1
            syncESDELanguageIfWritable()
        }
    }

    // First-launch setup wizard & Portable mode state
    var hasCompletedSetup: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedSetup, forKey: DefaultsKey.hasCompletedSetup)
        }
    }
    var isSetupWizardPresented: Bool = false

    var storageMode: StorageMode {
        didSet {
            UserDefaults.standard.set(storageMode.rawValue, forKey: DefaultsKey.storageMode)
            rebuildPaths()
        }
    }
    var portableRootPath: String {
        didSet {
            UserDefaults.standard.set(portableRootPath, forKey: DefaultsKey.portableRootPath)
            rebuildPaths()
        }
    }

    // Configuration overrides (empty string = auto-detect from Portable root or ES-DE)
    var esdeDataPathOverride: String {
        didSet {
            UserDefaults.standard.set(esdeDataPathOverride, forKey: DefaultsKey.esdeDataPath)
            rebuildPaths()
        }
    }
    var romsPathOverride: String {
        didSet {
            UserDefaults.standard.set(romsPathOverride, forKey: DefaultsKey.romsPath)
            rebuildPaths()
        }
    }
    var mediaPathOverride: String {
        didSet {
            UserDefaults.standard.set(mediaPathOverride, forKey: DefaultsKey.mediaPath)
            rebuildPaths()
        }
    }
    var esdeAppPathOverride: String {
        didSet {
            UserDefaults.standard.set(esdeAppPathOverride, forKey: DefaultsKey.esdeAppPath)
            rebuildPaths()
        }
    }
    var emulatorsPathOverride: String {
        didSet {
            UserDefaults.standard.set(emulatorsPathOverride, forKey: DefaultsKey.emulatorsPath)
            rebuildPaths()
        }
    }
    var biosPathOverride: String {
        didSet {
            UserDefaults.standard.set(biosPathOverride, forKey: DefaultsKey.biosPath)
            rebuildPaths()
        }
    }

    var paths: ESDEPaths
    var systems: [GameSystem] = []
    var games: [GameEntry] = []
    var findRules: FindRuleSet = ESFindRulesParser.builtInFallbackRules()
    var scraperConfig: ScraperConfiguration

    var selectedFilter: SidebarFilter = .allGames
    var selectedGenre: String?
    var selectedGameID: String?
    var searchText: String = ""
    var sortOrder: GameSortOrder {
        didSet {
            UserDefaults.standard.set(sortOrder.rawValue, forKey: DefaultsKey.sortOrder)
        }
    }
    var coverScale: Double {
        didSet {
            UserDefaults.standard.set(coverScale, forKey: DefaultsKey.coverScale)
        }
    }

    var isInspectorPresented: Bool = true
    var isLoading: Bool = false
    var isDemoMode: Bool = false
    var statusMessage: String?
    var alertMessage: String?
    var alertActionTitle: String?
    var alertActionURL: URL?

    // V2: Drag-and-drop ROM import state
    var pendingImportItems: [ImportItem] = []
    var isImportSheetPresented: Bool = false
    var isImporting: Bool = false

    // V2: Metadata editor sheet
    var editingGame: GameEntry?
    var editorPromptBanner: String?

    // Single & batch game deletion state
    var isMultiSelectMode: Bool = false
    var multiSelectedGameIDs: Set<String> = []
    var pendingDeleteGames: [GameEntry] = []
    var isDeleteConfirmPresented: Bool = false
    var deleteMediaWithROM: Bool = true

    // V2: Scraper progress state
    var isScrapeSheetPresented: Bool = false
    var isScraping: Bool = false
    var scrapeProgressCurrent: Int = 0
    var scrapeProgressTotal: Int = 0
    var scrapeCurrentGameName: String = ""
    var scrapeCurrentGameID: String?
    var scrapeLog: [String] = []
    @ObservationIgnored
    private var scrapeTask: Task<Void, Never>?

    // V3: Managed emulator lifecycle & config preset sync state
    var isEmulatorManagerPresented: Bool = false
    var emulatorStatuses: [EmulatorStatus] = []
    var isCheckingEmulatorUpdates: Bool = false
    var installingEmulatorID: String?
    var isBatchInstallingEmulators: Bool = false
    var batchInstallProgressText: String?
    @ObservationIgnored
    private var batchInstallTask: Task<Void, Never>?
    var emulatorPresetProfile: EmulatorPresetProfile
    var coreOverrideStore: EmulatorCoreOverrideStore
    var coreSettingsGame: GameEntry?
    var configSyncRevision: Int = 0
    var biosAuditRevision: Int = 0
    var downloadingCoreFilename: String?
    var isBatchDownloadingCores: Bool = false
    var batchCoreDownloadProgressText: String?
    @ObservationIgnored
    private var batchCoreDownloadTask: Task<Void, Never>?
    var isDownloadingRetroArchAssets: Bool = false
    var retroArchAssetsProgressText: String?
    @ObservationIgnored
    private var retroArchAssetsTask: Task<Void, Never>?

    // V4: Keyboard / gamepad navigation, app updates & save cloud sync
    var coverGridColumnCount: Int = 4
    var availableAppUpdate: AppReleaseInfo?
    var isCheckingAppUpdate: Bool = false
    var autoCheckAppUpdates: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckAppUpdates, forKey: DefaultsKey.autoCheckUpdates)
        }
    }
    var isSaveManagerPresented: Bool = false
    var saveCloudRootOverride: String {
        didSet {
            UserDefaults.standard.set(saveCloudRootOverride, forKey: DefaultsKey.saveCloudRoot)
            if isSaveManagerPresented {
                refreshSaveStatuses()
            }
        }
    }
    var saveStatuses: [SaveLocationStatus] = []

    let processMonitor: ESDEProcessMonitor
    let launchService: GameLaunchService
    let gamepadService: GamepadNavigationService

    var isESDERunning: Bool {
        processMonitor.isESDERunning
    }

    init() {
        let defaults = UserDefaults.standard
        let completedSetup = defaults.bool(forKey: DefaultsKey.hasCompletedSetup)
        let savedMode = defaults.string(forKey: DefaultsKey.storageMode)
            .flatMap(StorageMode.init(rawValue:)) ?? .portable
        let savedPortableRoot = defaults.string(forKey: DefaultsKey.portableRootPath)
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            ?? PortableWorkspaceLayout.defaultRootDirectory().path
        let dataOverride = defaults.string(forKey: DefaultsKey.esdeDataPath) ?? ""
        let romsOverride = defaults.string(forKey: DefaultsKey.romsPath) ?? ""
        let mediaOverride = defaults.string(forKey: DefaultsKey.mediaPath) ?? ""
        let appOverride = defaults.string(forKey: DefaultsKey.esdeAppPath) ?? ""
        let emuOverride = defaults.string(forKey: DefaultsKey.emulatorsPath) ?? ""
        let biosOverride = defaults.string(forKey: DefaultsKey.biosPath) ?? ""

        self.hasCompletedSetup = completedSetup
        self.isSetupWizardPresented = !completedSetup
        self.storageMode = savedMode
        self.portableRootPath = savedPortableRoot
        self.esdeDataPathOverride = dataOverride
        self.romsPathOverride = romsOverride
        self.mediaPathOverride = mediaOverride
        self.esdeAppPathOverride = appOverride
        self.emulatorsPathOverride = emuOverride
        self.biosPathOverride = biosOverride

        let savedScale = defaults.double(forKey: DefaultsKey.coverScale)
        self.coverScale = savedScale >= 110 && savedScale <= 280 ? savedScale : 170

        let savedSort = defaults.string(forKey: DefaultsKey.sortOrder).flatMap(GameSortOrder.init(rawValue:))
        self.sortOrder = savedSort ?? .name

        let savedLang = defaults.string(forKey: DefaultsKey.appLanguage).flatMap(AppLanguage.init(rawValue:)) ?? .system
        self.appLanguage = savedLang
        CartridgeBayL10n.shared.language = savedLang

        self.paths = Self.computePaths(
            storageMode: savedMode,
            portableRoot: savedPortableRoot,
            dataOverride: dataOverride,
            romsOverride: romsOverride,
            mediaOverride: mediaOverride,
            appOverride: appOverride,
            emulatorsOverride: emuOverride,
            biosOverride: biosOverride
        )
        self.scraperConfig = ScraperConfiguration.load()
        self.emulatorPresetProfile = EmulatorPresetProfile.load()
        self.coreOverrideStore = EmulatorCoreOverrideStore.load()

        if defaults.object(forKey: DefaultsKey.autoCheckUpdates) == nil {
            self.autoCheckAppUpdates = true
        } else {
            self.autoCheckAppUpdates = defaults.bool(forKey: DefaultsKey.autoCheckUpdates)
        }
        self.saveCloudRootOverride = defaults.string(forKey: DefaultsKey.saveCloudRoot) ?? ""

        self.processMonitor = ESDEProcessMonitor()
        self.launchService = GameLaunchService()
        self.gamepadService = GamepadNavigationService()

        self.gamepadService.shouldAcceptInput = { [weak self] in
            guard let self else { return false }
            return !self.isESDERunning
                && !self.launchService.isLaunchingOrRunning
                && !self.isSetupWizardPresented
                && !self.isImportSheetPresented
                && !self.isDeleteConfirmPresented
                && self.editingGame == nil
                && self.coreSettingsGame == nil
                && !self.isScrapeSheetPresented
                && !self.isEmulatorManagerPresented
                && !self.isSaveManagerPresented
        }
        self.gamepadService.onNavigate = { [weak self] direction in
            self?.navigateSelection(direction)
        }
        self.gamepadService.onConfirm = { [weak self] in
            self?.launchSelectedGame()
        }
        self.gamepadService.onToggleFavorite = { [weak self] in
            self?.toggleFavoriteSelectedGame()
        }
        self.gamepadService.onPreviousFilter = { [weak self] in
            self?.cycleSidebarFilter(delta: -1)
        }
        self.gamepadService.onNextFilter = { [weak self] in
            self?.cycleSidebarFilter(delta: 1)
        }
        self.gamepadService.onLaunchBigPicture = { [weak self] in
            self?.launchBigPicture()
        }

        self.processMonitor.onESDETerminated = { [weak self] in
            self?.reloadGamelistsAfterESDEExit()
        }
    }

    // MARK: - Computed Library Slices

    var systemsWithGames: [GameSystem] {
        let counts = gameCountsBySystem
        return systems.filter { (counts[$0.name] ?? 0) > 0 }
    }

    var gameCountsBySystem: [String: Int] {
        var counts: [String: Int] = [:]
        for game in games where !game.isHidden {
            counts[game.systemName, default: 0] += 1
        }
        return counts
    }

    var availableGenres: [String] {
        let set = Set(
            games.compactMap { game -> String? in
                guard !game.isHidden, let genre = game.genre?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !genre.isEmpty else {
                    return nil
                }
                return genre
            }
        )
        return set.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var visibleGamesCount: Int {
        games.filter { !$0.isHidden }.count
    }

    var favoritesCount: Int {
        games.filter { !$0.isHidden && $0.isFavorite }.count
    }

    var recentlyPlayedCount: Int {
        games.filter { !$0.isHidden && $0.lastPlayed != nil }.count
    }

    var filteredGames: [GameEntry] {
        var result = games.filter { !$0.isHidden }

        switch selectedFilter {
        case .allGames:
            break
        case .favorites:
            result = result.filter(\.isFavorite)
        case .recentlyPlayed:
            result = result.filter { $0.lastPlayed != nil }
        case .system(let name):
            result = result.filter { $0.systemName == name }
        }

        if let selectedGenre, !selectedGenre.isEmpty {
            result = result.filter {
                $0.genre?.localizedCaseInsensitiveCompare(selectedGenre) == .orderedSame
            }
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            result = result.filter { game in
                game.name.localizedCaseInsensitiveContains(query)
                    || (game.genre?.localizedCaseInsensitiveContains(query) ?? false)
                    || (game.developer?.localizedCaseInsensitiveContains(query) ?? false)
                    || game.systemName.localizedCaseInsensitiveContains(query)
            }
        }

        switch sortOrder {
        case .name:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastPlayed:
            result.sort { lhs, rhs in
                let lDate = lhs.lastPlayed ?? .distantPast
                let rDate = rhs.lastPlayed ?? .distantPast
                if lDate != rDate {
                    return lDate > rDate
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .playCount:
            result.sort { lhs, rhs in
                if lhs.playCount != rhs.playCount {
                    return lhs.playCount > rhs.playCount
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        case .rating:
            result.sort { lhs, rhs in
                let lRating = lhs.rating ?? -1
                let rRating = rhs.rating ?? -1
                if lRating != rRating {
                    return lRating > rRating
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }

        return result
    }

    var selectedGame: GameEntry? {
        guard let selectedGameID else { return nil }
        return games.first(where: { $0.id == selectedGameID })
    }

    var currentTitle: String {
        switch selectedFilter {
        case .allGames:
            return CartridgeBayL10n.tr("sidebar.allGames", "全部游戏")
        case .favorites:
            return CartridgeBayL10n.tr("sidebar.favorites", "我的收藏")
        case .recentlyPlayed:
            return CartridgeBayL10n.tr("sidebar.recentlyPlayed", "最近游玩")
        case .system(let name):
            return system(named: name)?.fullName ?? name.uppercased()
        }
    }

    func system(named name: String) -> GameSystem? {
        systems.first(where: { $0.name == name })
    }

    // MARK: - Loading & Demo Mode

    func loadLibrary() async {
        isLoading = true
        isDemoMode = false
        rebuildPaths()
        let activePaths = paths

        let snapshot = await Task.detached(priority: .userInitiated) { () -> ([GameSystem], FindRuleSet, [GameEntry]) in
            let loadedSystems = ESSystemsParser.loadSystems(paths: activePaths)
            let loadedRules = ESFindRulesParser.loadRules(paths: activePaths)
            let loadedGames = ROMScanner.scanLibrary(paths: activePaths, systems: loadedSystems)
            return (loadedSystems, loadedRules, loadedGames)
        }.value

        systems = snapshot.0
        findRules = snapshot.1
        games = snapshot.2
        isLoading = false

        if let selectedGameID, !games.contains(where: { $0.id == selectedGameID }) {
            self.selectedGameID = nil
        }

        if let selectedGenre, !availableGenres.contains(selectedGenre) {
            self.selectedGenre = nil
        }

        if games.isEmpty {
            statusMessage = CartridgeBayL10n.fmt("status.noROMs", "未在 %@ 检测到游戏 ROM", paths.romsDirectory.path)
        } else {
            statusMessage = CartridgeBayL10n.fmt("status.loadedGames", "已加载 %d 款游戏", games.count)
        }
    }

    func reloadGamelistsAfterESDEExit() {
        guard !isDemoMode, !games.isEmpty else { return }
        let activePaths = paths
        let currentGames = games
        Task {
            let refreshed = await Task.detached(priority: .userInitiated) {
                ROMScanner.reloadMetadata(for: currentGames, paths: activePaths)
            }.value
            self.games = refreshed
            self.statusMessage = CartridgeBayL10n.tr("status.esdeSynced", "ES-DE 已退出，已重新同步 gamelist.xml")
        }
    }

    func loadDemoLibrary() {
        let demo = DemoLibraryGenerator.makeDemoLibrary()
        systems = demo.systems
        games = demo.games
        isDemoMode = true
        selectedFilter = .allGames
        selectedGenre = nil
        selectedGameID = demo.games.first?.id
        statusMessage = CartridgeBayL10n.tr("status.demoLoaded", "演示模式：展示 12 款原创示例游戏")
    }

    func exitDemoLibrary() {
        Task {
            await loadLibrary()
        }
    }

    // MARK: - Launch & Metadata Actions

    func launchGame(_ game: GameEntry) {
        if isDemoMode {
            alertMessage = CartridgeBayL10n.tr("alert.demoLaunch", "当前处于演示模式，未关联真实 ROM 文件。请先配置本地 ROM 目录。")
            return
        }
        if isESDERunning {
            alertMessage = CartridgeBayL10n.tr("alert.esdeLaunchBlocked", "ES-DE 正在运行中。为避免数据覆盖，请先退出 ES-DE 后再从桌面端启动游戏。")
            return
        }
        guard let system = system(named: game.systemName) else {
            alertMessage = CartridgeBayL10n.fmt("alert.missingSystemConfig", "未找到机种 '%@' 的启动配置。", game.systemName)
            return
        }

        let builder = makeLaunchCommandBuilder()
        if let preferred = system.defaultCommand(preferredLabel: game.altEmulator) {
            do {
                let command = try builder.build(
                    for: game,
                    system: system,
                    findRules: findRules,
                    paths: paths,
                    commandOverride: preferred
                )
                executeLaunch(game: game, command: command)
                return
            } catch LaunchCommandError.coreNotFound(let placeholder, let coreName, _)
                where placeholder.uppercased().contains("RETROARCH")
                    && RetroArchCoreDownloader.isValidCoreFilename(coreName) {
                autoDownloadCoreAndLaunch(
                    coreFilename: coreName,
                    preferred: preferred,
                    game: game,
                    system: system
                )
                return
            } catch {
                // Fall through to normal fallback resolution below.
            }
        }

        launchWithFallback(game: game, system: system, builder: builder)
    }

    private func autoDownloadCoreAndLaunch(
        coreFilename: String,
        preferred: EmulatorCommand,
        game: GameEntry,
        system: GameSystem
    ) {
        guard downloadingCoreFilename == nil, !isBatchDownloadingCores else {
            statusMessage = CartridgeBayL10n.fmt("status.coreDownloadingWait", "正在下载核心 %@，请稍候…", coreFilename)
            return
        }

        let targetDir = makeBIOSAuditService()
            .retroArchCoreDirectories(findRules: findRules)
            .first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)

        downloadingCoreFilename = coreFilename
        statusMessage = CartridgeBayL10n.fmt("status.coreAutoDownloading", "缺少 RetroArch 核心 %@，正在自动下载并启动…", coreFilename)

        Task {
            defer { downloadingCoreFilename = nil }
            let builder = makeLaunchCommandBuilder()
            do {
                try await RetroArchCoreDownloader().download(coreFilename: coreFilename, into: targetDir)
                biosAuditRevision += 1
                statusMessage = CartridgeBayL10n.fmt("status.coreDownloadedLaunching", "已下载核心 %@，正在使用 RetroArch 启动…", coreFilename)
                let command = try builder.build(
                    for: game,
                    system: system,
                    findRules: findRules,
                    paths: paths,
                    commandOverride: preferred
                )
                executeLaunch(game: game, command: command)
            } catch {
                // If online core download fails, gracefully try alternative emulators before showing error.
                launchWithFallback(game: game, system: system, builder: builder)
            }
        }
    }

    private func launchWithFallback(
        game: GameEntry,
        system: GameSystem,
        builder: LaunchCommandBuilder
    ) {
        do {
            let command = try builder.build(
                for: game,
                system: system,
                findRules: findRules,
                paths: paths
            )
            if let fallbackFrom = command.fallbackFromLabel {
                statusMessage = CartridgeBayL10n.fmt(
                    "status.launchFallback",
                    "「%@」不可用，已自动切换为「%@」启动",
                    fallbackFrom,
                    command.emulatorLabel
                )
            }
            executeLaunch(game: game, command: command)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func executeLaunch(game: GameEntry, command: LaunchCommand) {
        var finalCommand = command
        if command.executableURL.path.lowercased().contains("retroarch") {
            let syncService = EmulatorConfigSyncService()
            syncService.syncRetroArchLanguage()
            if let target = activeCoreTarget(for: game),
               let overrideURL = syncService.existingRetroArchOverrideURL(for: target, gameID: game.id),
               !command.arguments.contains("--appendconfig") {
                var args = command.arguments
                args.insert(contentsOf: ["--appendconfig", overrideURL.path], at: 0)
                finalCommand = LaunchCommand(
                    executableURL: command.executableURL,
                    arguments: args,
                    workingDirectoryURL: command.workingDirectoryURL,
                    emulatorLabel: command.emulatorLabel,
                    fallbackFromLabel: command.fallbackFromLabel
                )
            }
        }
        do {
            try launchService.launch(
                game: game,
                command: finalCommand,
                onSessionEnded: { [weak self] endedGame, elapsed in
                    self?.recordPlaySession(for: endedGame, duration: elapsed)
                },
                onLaunchFailed: { [weak self] _, message in
                    self?.alertMessage = message
                }
            )
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func toggleFavorite(for game: GameEntry) {
        guard ensureWritable() else { return }
        let newValue = !game.isFavorite
        let update = GameMetadataUpdate { update in
            update.isFavorite = newValue
        }
        applyMetadataUpdate(update, to: game) { entry in
            entry.isFavorite = newValue
        }
    }

    func setAltEmulator(_ label: String?, for game: GameEntry) {
        guard ensureWritable() else { return }
        let normalized = (label?.isEmpty == false) ? label : nil
        let update = GameMetadataUpdate { update in
            update.altEmulator = normalized
            update.clearAltEmulator = normalized == nil
        }
        applyMetadataUpdate(update, to: game) { entry in
            entry.altEmulator = normalized
        }
    }

    func saveGameEdits(
        for game: GameEntry,
        update: GameMetadataUpdate,
        newCoverImageURL: URL?
    ) {
        guard ensureWritable() else { return }

        var savedCoverURL: URL?
        if let newCoverImageURL {
            if isDemoMode {
                savedCoverURL = newCoverImageURL
            } else {
                do {
                    let imageData = try Data(contentsOf: newCoverImageURL)
                    let ext = newCoverImageURL.pathExtension.isEmpty ? "png" : newCoverImageURL.pathExtension
                    let target = MediaSaveTarget(
                        mediaDirectory: paths.mediaDirectory,
                        systemName: game.systemName,
                        relativePath: game.relativePath,
                        kind: .covers,
                        fileExtension: ext
                    )
                    let destination = try MediaResolver.saveMediaData(
                        imageData,
                        to: target,
                        overwrite: true
                    )
                    if let oldCover = game.media.coverURL {
                        CoverImageCache.shared.remove(for: oldCover)
                    }
                    CoverImageCache.shared.remove(for: destination)
                    savedCoverURL = destination
                } catch {
                    alertMessage = CartridgeBayL10n.fmt("alert.saveCoverFailed", "保存封面图片失败：%@", error.localizedDescription)
                    return
                }
            }
        }

        applyMetadataUpdate(update, to: game) { entry in
            if let name = update.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                entry.name = name
            }
            if let scrapeTitle = update.scrapeTitle {
                let trimmed = scrapeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.scrapeTitle = trimmed.isEmpty ? nil : trimmed
            }
            if let desc = update.description {
                let trimmed = desc.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.description = trimmed.isEmpty ? nil : trimmed
            }
            if let genre = update.genre {
                let trimmed = genre.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.genre = trimmed.isEmpty ? nil : trimmed
            }
            if let developer = update.developer {
                let trimmed = developer.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.developer = trimmed.isEmpty ? nil : trimmed
            }
            if let publisher = update.publisher {
                let trimmed = publisher.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.publisher = trimmed.isEmpty ? nil : trimmed
            }
            if let players = update.players {
                let trimmed = players.trimmingCharacters(in: .whitespacesAndNewlines)
                entry.players = trimmed.isEmpty ? nil : trimmed
            }
            if update.clearRating {
                entry.rating = nil
            } else if let rating = update.rating {
                entry.rating = min(1.0, max(0.0, rating))
            }
            if update.clearReleaseDate {
                entry.releaseDate = nil
            } else if let date = update.releaseDate {
                entry.releaseDate = date
            }
            if let fav = update.isFavorite {
                entry.isFavorite = fav
            }
            if let savedCoverURL {
                entry.media.coverURL = savedCoverURL
            }
        }
        statusMessage = CartridgeBayL10n.fmt("status.savedEdits", "已保存「%@」的修改", update.name ?? game.name)
    }

    // MARK: - V2: Drag-and-Drop ROM Import

    func presentImportPicker() {
        let panel = NSOpenPanel()
        panel.title = CartridgeBayL10n.tr("import.pickerTitle", "选择要导入的 ROM 文件或文件夹")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        prepareImport(from: panel.urls)
    }

    func presentPackageInstallPicker() {
        let panel = NSOpenPanel()
        panel.title = CartridgeBayL10n.tr("package.pickerTitle", "选择要安装的 DLC / 补丁 / CIA 包文件")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = EmulatorPackageKind.allCases.compactMap {
            UTType(filenameExtension: $0.fileExtension)
        }
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        if isEmulatorManagerPresented {
            isEmulatorManagerPresented = false
        }
        prepareImport(from: panel.urls)
    }

    func prepareImport(from urls: [URL]) {
        guard !urls.isEmpty else { return }
        if isDemoMode {
            alertMessage = CartridgeBayL10n.tr("alert.demoImportBlocked", "演示模式下不支持导入真实 ROM，请先点击侧边栏底部「退出演示」。")
            return
        }
        if systems.isEmpty {
            systems = ESSystemsParser.loadSystems(paths: paths)
        }
        let activeSystems = systems
        Task {
            let items = await Task.detached(priority: .userInitiated) {
                ROMImportClassifier.prepareItems(from: urls, systems: activeSystems)
            }.value
            if items.isEmpty {
                self.alertMessage = CartridgeBayL10n.tr("alert.importEmpty", "未在所选内容中找到可导入的文件。")
                return
            }
            self.pendingImportItems = items
            self.isImportSheetPresented = true
        }
    }

    func executeImport(
        items: [ImportItem],
        mode: ROMImportMode,
        collisionPolicy: ROMCollisionPolicy
    ) async {
        isImporting = true
        let activeSystems = systems
        let activeFindRules = findRules
        let extraAppDirs = makeLaunchCommandBuilder().additionalAppDirectories
        let packageURLs = items.filter { $0.installablePackageKind != nil }.map(\.primaryURL)
        let romItems = items.filter { $0.installablePackageKind == nil }
        let threeDSROMDir = activeSystems.first {
            let key = $0.name.lowercased()
            return key == "n3ds" || key == "3ds"
        }?.romDirectory ?? paths.romsDirectory.appendingPathComponent("n3ds", isDirectory: true)
        let ps3ROMDir = activeSystems.first {
            $0.name.lowercased() == "ps3"
        }?.romDirectory ?? paths.romsDirectory.appendingPathComponent("ps3", isDirectory: true)

        let (result, packageOutcome) = await Task.detached(priority: .userInitiated) {
            let romResult = romItems.isEmpty
                ? ROMImportResult()
                : ROMImporter.importItems(
                    romItems,
                    systems: activeSystems,
                    mode: mode,
                    collisionPolicy: collisionPolicy
                )
            let pkgResult = packageURLs.isEmpty
                ? PackageInstallOutcome()
                : PackageInstallService(additionalAppDirectories: extraAppDirs).install(
                    files: packageURLs,
                    findRules: activeFindRules,
                    threeDSROMDirectory: threeDSROMDir,
                    ps3ROMDirectory: ps3ROMDir
                )
            return (romResult, pkgResult)
        }.value

        isImporting = false
        isImportSheetPresented = false
        pendingImportItems = []

        let previousGameIDs = Set(games.map(\.id))
        await loadLibrary()

        let totalImported = result.importedCount + packageOutcome.installedFiles.count
        let totalSkipped = result.skippedCount
        let allFailures = result.failedItems + packageOutcome.failures

        if allFailures.isEmpty {
            if !packageOutcome.installedFiles.isEmpty && romItems.isEmpty {
                statusMessage = CartridgeBayL10n.fmt(
                    "status.packageInstallDone",
                    "已安装 %d 个包文件",
                    packageOutcome.installedFiles.count
                )
            } else {
                statusMessage = CartridgeBayL10n.fmt(
                    "status.importDone",
                    "导入完成：新增 %d 款，跳过 %d 款",
                    totalImported,
                    totalSkipped
                )
            }
        } else {
            let firstErrors = allFailures.prefix(3).map { "\($0.fileName)：\($0.reason)" }.joined(separator: "\n")
            alertMessage = CartridgeBayL10n.fmt(
                "alert.importPartialFail",
                "导入完成 %d 款，跳过 %d 款，失败 %d 款：\n%@",
                totalImported,
                totalSkipped,
                allFailures.count,
                firstErrors
            )
        }

        if (!romItems.isEmpty || !packageOutcome.installedFiles.isEmpty),
           scraperConfig.autoScrapeAfterImport,
           !isESDERunning,
           !isDemoMode,
           scraperConfig.hasActiveCredentials {
            let newlyImported = games.filter { !previousGameIDs.contains($0.id) && $0.media.coverURL == nil }
            if !newlyImported.isEmpty {
                autoScrapeImportedGames(newlyImported)
            }
        }
    }

    private func autoScrapeImportedGames(_ targets: [GameEntry]) {
        guard !targets.isEmpty, !isScraping else { return }

        isScraping = true
        scrapeProgressCurrent = 0
        scrapeProgressTotal = targets.count
        scrapeCurrentGameName = targets.first?.name ?? ""
        scrapeCurrentGameID = targets.first?.id
        scrapeLog = []

        let activePaths = paths
        let activeConfig = scraperConfig
        let lockState = processMonitor.writeLockState
        let service = GameScraperService()

        scrapeTask = Task {
            var successCount = 0
            for (index, target) in targets.enumerated() {
                if Task.isCancelled || lockState.isESDERunning {
                    break
                }
                self.scrapeCurrentGameName = target.name
                self.scrapeCurrentGameID = target.id
                self.statusMessage = CartridgeBayL10n.fmt(
                    "status.autoScrapingImported",
                    "正在后台自动匹配刮削封面（%d/%d）：%@",
                    index + 1,
                    targets.count,
                    target.name
                )

                if let updated = try? await service.scrapeAndSave(
                    game: target,
                    paths: activePaths,
                    config: activeConfig,
                    writeLockState: lockState
                ) {
                    Self.invalidateCache(for: target.media)
                    Self.invalidateCache(for: updated.media)
                    if let idx = self.games.firstIndex(where: { $0.id == updated.id }) {
                        self.games[idx] = updated
                    }
                    successCount += 1
                }
                self.scrapeProgressCurrent = index + 1
            }

            self.isScraping = false
            self.scrapeCurrentGameID = nil
            self.scrapeTask = nil
            if successCount > 0 {
                self.statusMessage = CartridgeBayL10n.fmt(
                    "status.autoScrapeDone",
                    "后台自动匹配刮削完成：成功 %d / %d 款",
                    successCount,
                    targets.count
                )
            }
        }
    }

    // MARK: - V2: Scraper Actions

    func saveScraperConfig(_ newConfig: ScraperConfiguration) {
        scraperConfig = newConfig
        do {
            try newConfig.save()
            statusMessage = CartridgeBayL10n.tr("status.scraperSaved", "已保存刮削器设置")
        } catch {
            alertMessage = CartridgeBayL10n.fmt("alert.scraperSaveFailed", "保存刮削器设置失败：%@", error.localizedDescription)
        }
    }

    func scrapeGame(_ game: GameEntry) {
        scrapeGames([game])
    }

    func scrapeMissingCoversInCurrentView() {
        let targets = filteredGames.filter { $0.media.coverURL == nil }
        if targets.isEmpty {
            let msg = CartridgeBayL10n.tr("alert.allHaveCovers", "当前列表中的所有游戏均已有封面，无需重复刮削。")
            statusMessage = msg
            alertMessage = msg
            return
        }
        scrapeGames(targets)
    }

    func scrapeGames(_ targets: [GameEntry]) {
        guard !targets.isEmpty else { return }
        if isDemoMode {
            alertMessage = CartridgeBayL10n.tr("alert.demoScrapeBlocked", "演示模式不支持联网刮削，请先切换回本地媒体库。")
            return
        }
        if isESDERunning {
            alertMessage = ScraperError.writeLockedByESDE.errorDescription
            return
        }
        if !scraperConfig.hasActiveCredentials {
            alertMessage = CartridgeBayL10n.fmt("alert.scraperMissingCreds", "请先在「设置 → 刮削器」中填写 %@ 的 API 凭据。", scraperConfig.provider.title)
            return
        }
        if isScraping {
            isScrapeSheetPresented = true
            return
        }

        isScraping = true
        isScrapeSheetPresented = true
        scrapeProgressCurrent = 0
        scrapeProgressTotal = targets.count
        scrapeCurrentGameName = targets.first?.name ?? ""
        scrapeCurrentGameID = targets.first?.id
        scrapeLog = []

        let activePaths = paths
        let activeConfig = scraperConfig
        let lockState = processMonitor.writeLockState
        let service = GameScraperService()

        scrapeTask = Task {
            let isSingleScrape = targets.count == 1
            var successCount = 0
            var failCount = 0
            var singleFailureReason: String?

            for (index, target) in targets.enumerated() {
                if Task.isCancelled {
                    self.scrapeLog.append(CartridgeBayL10n.tr("scrape.cancelledLog", "⏹ 已取消刮削"))
                    break
                }

                self.scrapeCurrentGameName = target.name
                self.scrapeCurrentGameID = target.id

                do {
                    let updated = try await service.scrapeAndSave(
                        game: target,
                        paths: activePaths,
                        config: activeConfig,
                        writeLockState: lockState
                    )
                    Self.invalidateCache(for: target.media)
                    Self.invalidateCache(for: updated.media)

                    if let idx = self.games.firstIndex(where: { $0.id == updated.id }) {
                        self.games[idx] = updated
                    }
                    successCount += 1
                    self.scrapeLog.append("✓ \(target.name) → \(updated.name)")
                } catch {
                    failCount += 1
                    singleFailureReason = error.localizedDescription
                    self.scrapeLog.append("✗ \(target.name)：\(error.localizedDescription)")
                }

                self.scrapeProgressCurrent = index + 1
            }

            let wasCancelled = Task.isCancelled
            self.isScraping = false
            self.scrapeCurrentGameName = ""
            self.scrapeCurrentGameID = nil
            self.statusMessage = CartridgeBayL10n.fmt("status.scrapeDone", "刮削完成：成功 %d 款，未匹配/失败 %d 款", successCount, failCount)

            if isSingleScrape && failCount > 0 && !wasCancelled, let failedGame = targets.first {
                let latestGame = self.games.first(where: { $0.id == failedGame.id }) ?? failedGame
                self.isScrapeSheetPresented = false
                try? await Task.sleep(for: .milliseconds(250))
                self.editorPromptBanner = CartridgeBayL10n.fmt(
                    "editor.scrapeFailedPrompt",
                    "未能自动刮削到封面（%@）。可修改显示名称（如改为英文原名）后点击「保存并重新刮削」，或手动更换封面。",
                    singleFailureReason ?? ""
                )
                self.editingGame = latestGame
            }
        }
    }

    func cancelScraping() {
        scrapeTask?.cancel()
    }

    // MARK: - V3: Emulator Manager & Preset Sync

    func openEmulatorManager() {
        if emulatorStatuses.isEmpty {
            refreshLocalEmulatorStatuses()
        }
        isEmulatorManagerPresented = true
        if let mainWindow = NSApp.windows.first(where: { $0.title == "CartridgeBay" }) {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    func refreshLocalEmulatorStatuses() {
        let checker = makeEmulatorUpdateChecker()
        emulatorStatuses = checker.inspectAllLocal()
    }

    func checkEmulatorUpdates() async {
        isCheckingEmulatorUpdates = true
        let searchDirs = effectiveEmulatorSearchDirectories
        let results = await Task.detached(priority: .userInitiated) {
            await EmulatorUpdateChecker(searchDirectories: searchDirs).checkAll()
        }.value
        emulatorStatuses = results
        isCheckingEmulatorUpdates = false

        let updatableCount = results.filter { $0.updateState == .updateAvailable }.count
        if updatableCount > 0 {
            statusMessage = CartridgeBayL10n.fmt("status.emuUpdatesAvailable", "检测到 %d 款模拟器有新版本可用", updatableCount)
        } else {
            statusMessage = CartridgeBayL10n.tr("status.emuCheckDone", "已完成模拟器版本检查")
        }
    }

    func installOrUpdateEmulator(
        _ status: EmulatorStatus,
        targetDirectoryOverride: URL? = nil
    ) async {
        guard installingEmulatorID == nil else { return }

        let targetDir = targetDirectoryOverride ?? paths.emulatorsDirectory
        var searchDirs = effectiveEmulatorSearchDirectories
        if let targetDir, !searchDirs.contains(where: { $0.path == targetDir.standardizedFileURL.path }) {
            searchDirs.insert(targetDir.standardizedFileURL, at: 0)
        }

        installingEmulatorID = status.id
        statusMessage = CartridgeBayL10n.fmt("status.emuInstalling", "正在获取 %@ 最新版本并下载安装…", status.descriptor.displayName)

        do {
            var resolvedStatus = status
            if resolvedStatus.directDownloadURL == nil && resolvedStatus.descriptor.supportsAutomatedInstall {
                let descriptor = resolvedStatus.descriptor
                let checked = await Task.detached(priority: .userInitiated) {
                    await EmulatorUpdateChecker(searchDirectories: searchDirs).checkStatus(for: descriptor)
                }.value
                resolvedStatus = checked
            }

            guard resolvedStatus.directDownloadURL != nil else {
                installingEmulatorID = nil
                NSWorkspace.shared.open(resolvedStatus.releasePageURL)
                return
            }

            let statusToInstall = resolvedStatus
            let result = try await Task.detached(priority: .userInitiated) {
                try await EmulatorInstaller(targetDirectory: targetDir).install(status: statusToInstall)
            }.value

            installingEmulatorID = nil
            let updatedLocal = EmulatorUpdateChecker(searchDirectories: searchDirs).inspectLocal(descriptor: status.descriptor)
            if let idx = emulatorStatuses.firstIndex(where: { $0.id == status.id }) {
                emulatorStatuses[idx].installedAppURL = updatedLocal.installedAppURL ?? result.installedAppURL
                emulatorStatuses[idx].installedVersion = result.installedVersion ?? updatedLocal.installedVersion
                emulatorStatuses[idx].latestVersion = resolvedStatus.latestVersion
                emulatorStatuses[idx].directDownloadURL = resolvedStatus.directDownloadURL
                emulatorStatuses[idx].updateState = .upToDate
                emulatorStatuses[idx].checkError = nil
            }
            if status.id == "es-de" {
                rebuildPaths()
            }
            let versionNote = result.installedVersion.map { " (\($0))" } ?? ""
            statusMessage = CartridgeBayL10n.fmt("status.emuInstalled", "已安装 %@%@", status.descriptor.displayName, versionNote)
        } catch {
            installingEmulatorID = nil
            alertActionTitle = CartridgeBayL10n.fmt("alert.openDownloadPage", "打开 %@ 下载页", status.descriptor.displayName)
            alertActionURL = status.descriptor.preferredDownloadPageURL
            alertMessage = CartridgeBayL10n.fmt(
                "alert.emuInstallFailedWithHint",
                "%@ 自动安装失败：%@\n\n可点击下方按钮打开官方下载页手动下载，解压后拖入：\n%@",
                status.descriptor.displayName,
                error.localizedDescription,
                effectiveEmulatorsInstallDirectory.path
            )
        }
    }

    /// Resolves the latest macOS DMG/archive for `descriptor`, downloads and extracts it directly into `targetDirectory`.
    func downloadAndInstallEmulator(
        descriptor: ManagedEmulatorDescriptor,
        into targetDirectory: URL
    ) async throws -> EmulatorInstallResult {
        let normalizedTarget = targetDirectory.standardizedFileURL
        if !FileManager.default.fileExists(atPath: normalizedTarget.path) {
            try FileManager.default.createDirectory(at: normalizedTarget, withIntermediateDirectories: true)
        }

        var searchDirs = effectiveEmulatorSearchDirectories
        if !searchDirs.contains(where: { $0.path == normalizedTarget.path }) {
            searchDirs.insert(normalizedTarget, at: 0)
        }

        let checked = await Task.detached(priority: .userInitiated) {
            await EmulatorUpdateChecker(searchDirectories: searchDirs).checkStatus(for: descriptor)
        }.value

        guard checked.directDownloadURL != nil else {
            if let checkError = checked.checkError, !checkError.isEmpty {
                throw EmulatorInstallError.downloadFailed(checkError)
            }
            throw EmulatorInstallError.noDirectDownloadURL(descriptor.displayName)
        }

        let result = try await Task.detached(priority: .userInitiated) {
            try await EmulatorInstaller(targetDirectory: normalizedTarget).install(status: checked)
        }.value

        refreshLocalEmulatorStatuses()
        if descriptor.id == "es-de" {
            rebuildPaths()
        }
        return result
    }

    func installAllMissingEmulators() {
        guard !isBatchInstallingEmulators, installingEmulatorID == nil else { return }
        refreshLocalEmulatorStatuses()

        let missing = emulatorStatuses.filter {
            $0.installedAppURL == nil && $0.descriptor.supportsAutomatedInstall
        }
        guard !missing.isEmpty else {
            statusMessage = CartridgeBayL10n.tr("status.emuAllInstalled", "全部模拟器与 ES-DE 均已安装。")
            return
        }

        let targetDir = effectiveEmulatorsInstallDirectory
        isBatchInstallingEmulators = true
        batchInstallTask = Task {
            var succeeded: [String] = []
            var failed: [(descriptor: ManagedEmulatorDescriptor, reason: String)] = []

            for (index, item) in missing.enumerated() {
                if Task.isCancelled { break }
                installingEmulatorID = item.id
                batchInstallProgressText = CartridgeBayL10n.fmt(
                    "status.emuBatchProgress",
                    "正在安装 (%d/%d)：%@…",
                    index + 1,
                    missing.count,
                    item.descriptor.displayName
                )
                do {
                    _ = try await downloadAndInstallEmulator(
                        descriptor: item.descriptor,
                        into: targetDir
                    )
                    succeeded.append(item.descriptor.displayName)
                } catch {
                    failed.append((item.descriptor, error.localizedDescription))
                }
            }

            let wasCancelled = Task.isCancelled
            installingEmulatorID = nil
            isBatchInstallingEmulators = false
            batchInstallProgressText = nil
            batchInstallTask = nil
            refreshLocalEmulatorStatuses()

            if wasCancelled {
                statusMessage = CartridgeBayL10n.fmt("status.emuBatchCancelled", "已停止批量安装：已完成 %d 款", succeeded.count)
            } else if failed.isEmpty {
                statusMessage = CartridgeBayL10n.fmt("status.emuBatchDone", "批量安装完成：已成功安装 %d 款应用", succeeded.count)
            } else {
                statusMessage = CartridgeBayL10n.fmt("status.emuBatchPartial", "批量安装完成：成功 %d 款，失败 %d 款", succeeded.count, failed.count)
                if let firstFailed = failed.first {
                    alertActionTitle = CartridgeBayL10n.fmt("alert.openDownloadPage", "打开 %@ 下载页", firstFailed.descriptor.displayName)
                    alertActionURL = firstFailed.descriptor.preferredDownloadPageURL
                }
                alertMessage = failed.map {
                    "\($0.descriptor.displayName)：\($0.reason)\n下载页：\($0.descriptor.preferredDownloadPageURL.absoluteString)"
                }.joined(separator: "\n\n")
            }
        }
    }

    func cancelBatchEmulatorInstall() {
        batchInstallTask?.cancel()
    }

    func openEmulatorInFinder(_ status: EmulatorStatus) {
        guard let url = status.installedAppURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func buildConfigSyncPlans(
        profile: EmulatorPresetProfile,
        emulatorIDs: [String]
    ) -> [ConfigFileChangePlan] {
        EmulatorConfigSyncService().buildPlans(profile: profile, emulatorIDs: emulatorIDs)
    }

    func applyEmulatorPresets(profile: EmulatorPresetProfile, emulatorIDs: [String]) {
        emulatorPresetProfile = profile
        try? profile.save()

        let outcome = EmulatorConfigSyncService().apply(profile: profile, emulatorIDs: emulatorIDs)
        configSyncRevision += 1
        if outcome.failures.isEmpty {
            statusMessage = CartridgeBayL10n.fmt("status.configSynced", "已同步 %d 个配置文件（新增备份 %d 个）", outcome.updatedFiles.count, outcome.backedUpFiles.count)
        } else {
            alertMessage = CartridgeBayL10n.fmt("alert.configSyncPartialFail", "部分配置写入失败：\n%@", outcome.failures.joined(separator: "\n"))
        }
    }

    func restoreEmulatorBackups(for emulatorIDs: [String]) {
        let count = EmulatorConfigSyncService().restoreBackups(for: emulatorIDs)
        configSyncRevision += 1
        if count > 0 {
            statusMessage = CartridgeBayL10n.fmt("status.configRestored", "已恢复 %d 个原始模拟器配置文件备份", count)
        } else {
            statusMessage = CartridgeBayL10n.tr("status.configNoBackup", "没有找到可恢复的 .cartridgebay.bak 备份文件")
        }
    }

    // MARK: - Per-Core & Per-Game Graphics Overrides

    func activeCoreTarget(for game: GameEntry) -> EmulatorCoreTarget? {
        guard let system = system(named: game.systemName),
              let command = system.defaultCommand(preferredLabel: game.altEmulator) else {
            return nil
        }
        return EmulatorCoreTarget.resolve(from: command)
    }

    func effectiveGraphicsProfile(for game: GameEntry, target: EmulatorCoreTarget) -> EmulatorPresetProfile {
        coreOverrideStore.effectiveProfile(
            for: target,
            gameID: game.id,
            globalProfile: emulatorPresetProfile
        )
    }

    func hasCustomGraphicsOverride(for game: GameEntry, target: EmulatorCoreTarget) -> Bool {
        coreOverrideStore.hasOverride(for: target, gameID: game.id)
    }

    func applyCoreOverride(
        profile: EmulatorPresetProfile,
        target: EmulatorCoreTarget,
        game: GameEntry?,
        perGameScope: Bool
    ) {
        let syncService = EmulatorConfigSyncService()
        if target.isRetroArchCore {
            let key = (perGameScope && game != nil) ? "game:\(game!.id)" : target.id
            do {
                _ = try syncService.writeRetroArchOverride(profile: profile, forKey: key)
                if perGameScope, let game {
                    coreOverrideStore.gameOverrides[game.id] = profile
                } else {
                    coreOverrideStore.coreOverrides[target.id] = profile
                }
                try? coreOverrideStore.save()
                configSyncRevision += 1
                statusMessage = CartridgeBayL10n.fmt(
                    "status.coreOverrideSaved",
                    "已保存「%@」的专属画质设置，下次启动自动生效",
                    perGameScope ? (game?.name ?? target.displayName) : target.displayName
                )
            } catch {
                alertMessage = CartridgeBayL10n.fmt(
                    "alert.coreOverrideFailed",
                    "保存核心配置失败：%@",
                    error.localizedDescription
                )
            }
        } else {
            coreOverrideStore.coreOverrides[target.id] = profile
            try? coreOverrideStore.save()
            if EmulatorConfigSyncService.supportedEmulatorIDs.contains(target.emulatorID) {
                let outcome = syncService.apply(profile: profile, emulatorIDs: [target.emulatorID])
                configSyncRevision += 1
                if outcome.failures.isEmpty {
                    statusMessage = CartridgeBayL10n.fmt(
                        "status.coreOverrideSynced",
                        "已将画质设置同步到 %@ 配置文件",
                        target.displayName
                    )
                } else {
                    alertMessage = CartridgeBayL10n.fmt(
                        "alert.configSyncPartialFail",
                        "部分配置写入失败：\n%@",
                        outcome.failures.joined(separator: "\n")
                    )
                }
            } else {
                configSyncRevision += 1
                statusMessage = CartridgeBayL10n.fmt(
                    "status.coreOverrideSaved",
                    "已保存「%@」的专属画质设置，下次启动自动生效",
                    target.displayName
                )
            }
        }
    }

    func clearCoreOverride(target: EmulatorCoreTarget, game: GameEntry?, perGameScope: Bool) {
        let syncService = EmulatorConfigSyncService()
        if target.isRetroArchCore {
            if perGameScope, let game {
                coreOverrideStore.gameOverrides.removeValue(forKey: game.id)
                syncService.removeRetroArchOverride(forKey: "game:\(game.id)")
            } else {
                coreOverrideStore.coreOverrides.removeValue(forKey: target.id)
                syncService.removeRetroArchOverride(forKey: target.id)
            }
        } else {
            coreOverrideStore.coreOverrides.removeValue(forKey: target.id)
            if EmulatorConfigSyncService.supportedEmulatorIDs.contains(target.emulatorID) {
                _ = syncService.apply(profile: emulatorPresetProfile, emulatorIDs: [target.emulatorID])
            }
        }
        try? coreOverrideStore.save()
        configSyncRevision += 1
        statusMessage = CartridgeBayL10n.fmt(
            "status.coreOverrideCleared",
            "已恢复「%@」为全局默认画质设置",
            target.displayName
        )
    }

    func clearOverrideByKey(_ key: String, isGameOverride: Bool) {
        let syncService = EmulatorConfigSyncService()
        if isGameOverride {
            coreOverrideStore.gameOverrides.removeValue(forKey: key)
            syncService.removeRetroArchOverride(forKey: "game:\(key)")
        } else {
            coreOverrideStore.coreOverrides.removeValue(forKey: key)
            if key.hasPrefix("core:") {
                syncService.removeRetroArchOverride(forKey: key)
            } else if key.hasPrefix("emulator:") {
                let emulatorID = String(key.dropFirst("emulator:".count))
                if EmulatorConfigSyncService.supportedEmulatorIDs.contains(emulatorID) {
                    _ = syncService.apply(profile: emulatorPresetProfile, emulatorIDs: [emulatorID])
                }
            }
        }
        try? coreOverrideStore.save()
        configSyncRevision += 1
        statusMessage = CartridgeBayL10n.tr("status.overrideResetGlobal", "已恢复为全局默认画质设置")
    }

    // MARK: - Core & BIOS Audit

    func inspectBIOSStatuses() -> [BIOSCheckResult] {
        makeBIOSAuditService().inspectBIOS()
    }

    func inspectRetroArchCoreStatuses() -> [RetroArchCoreCheckResult] {
        makeBIOSAuditService().inspectRetroArchCores(systems: systems, findRules: findRules)
    }

    func importBIOSFiles(_ urls: [URL], into requirement: BIOSRequirement?) {
        guard !urls.isEmpty else { return }

        // Special handling for PS3 firmware packages (`PS3UPDAT.PUP`): pass to RPCS3 `--installfw` if installed.
        let pupFiles = urls.filter { $0.pathExtension.lowercased() == "pup" }
        let nonPupFiles = urls.filter { $0.pathExtension.lowercased() != "pup" }
        if !pupFiles.isEmpty {
            installPS3Firmware(pupFiles[0])
            if nonPupFiles.isEmpty {
                return
            }
        }

        let remainingURLs = nonPupFiles.isEmpty ? urls : nonPupFiles
        let service = makeBIOSAuditService()

        if let requirement {
            do {
                let copied = try service.importBIOSFiles(remainingURLs, into: requirement)
                biosAuditRevision += 1
                statusMessage = CartridgeBayL10n.fmt("status.biosImported", "已导入 %d 个 BIOS 文件", copied.count)
            } catch {
                alertMessage = error.localizedDescription
            }
            return
        }

        let outcome = service.autoImportBIOSFiles(remainingURLs)
        biosAuditRevision += 1
        if !outcome.failures.isEmpty {
            alertMessage = outcome.failures.joined(separator: "\n")
        } else if outcome.importedCount > 0 && outcome.unmatchedFiles.isEmpty {
            statusMessage = CartridgeBayL10n.fmt("status.biosAutoImported", "已自动归位 %d 个 BIOS 文件", outcome.importedCount)
        } else if outcome.importedCount > 0 {
            statusMessage = CartridgeBayL10n.fmt(
                "status.biosAutoPartial",
                "已归位 %d 个 BIOS，%d 个未识别（可使用对应行的「导入…」手动指定）",
                outcome.importedCount,
                outcome.unmatchedFiles.count
            )
        } else {
            statusMessage = CartridgeBayL10n.tr(
                "status.biosNoMatch",
                "未自动匹配到已知 BIOS 文件名，请使用对应行的「导入…」手动指定目录"
            )
        }
    }

    func openBIOSLocation(_ result: BIOSCheckResult) {
        if let matched = result.matchedFileURL, FileManager.default.fileExists(atPath: matched.path) {
            NSWorkspace.shared.activateFileViewerSelecting([matched])
            return
        }
        try? FileManager.default.createDirectory(at: result.targetDirectoryURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(result.targetDirectoryURL)
    }

    private func installPS3Firmware(_ pupURL: URL) {
        guard let rpcs3 = EmulatorCatalog.descriptor(id: "rpcs3"),
              let appURL = makeEmulatorUpdateChecker().inspectLocal(descriptor: rpcs3).installedAppURL else {
            statusMessage = CartridgeBayL10n.tr(
                "status.ps3FirmwareNeedsRPCS3",
                "尚未安装 RPCS3，请先在「安装与更新」中安装 RPCS3 后再导入 PS3UPDAT.PUP"
            )
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.arguments = ["--installfw", pupURL.path]
        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { [weak self] _, error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let error {
                    self.alertMessage = error.localizedDescription
                } else {
                    self.statusMessage = CartridgeBayL10n.tr(
                        "status.ps3FirmwareInstalling",
                        "已唤起 RPCS3 安装 PS3 固件，安装完成后点击「重新检测」刷新状态"
                    )
                }
            }
        }
    }

    func openRetroArchCoresFolder() {
        let dirs = makeBIOSAuditService().retroArchCoreDirectories(findRules: findRules)
        guard let target = dirs.first else { return }
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        NSWorkspace.shared.open(target)
    }

    func downloadRetroArchCore(_ coreFilename: String) async {
        guard downloadingCoreFilename == nil, !isBatchDownloadingCores else { return }
        let targetDir = makeBIOSAuditService()
            .retroArchCoreDirectories(findRules: findRules)
            .first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)

        downloadingCoreFilename = coreFilename
        defer { downloadingCoreFilename = nil }

        do {
            try await RetroArchCoreDownloader().download(coreFilename: coreFilename, into: targetDir)
            biosAuditRevision += 1
            statusMessage = CartridgeBayL10n.fmt("status.coreDownloaded", "已下载 RetroArch 核心：%@", coreFilename)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func downloadAllMissingRetroArchCores() {
        let missing = inspectRetroArchCoreStatuses().filter { !$0.isInstalled }
        guard !missing.isEmpty else {
            statusMessage = CartridgeBayL10n.tr("status.coresAllInstalled", "全部 RetroArch 核心均已安装。")
            return
        }
        runBatchCoreDownloads(cores: missing, isUpdate: false)
    }

    func updateAllInstalledRetroArchCores() {
        let installed = inspectRetroArchCoreStatuses().filter(\.isInstalled)
        guard !installed.isEmpty else {
            statusMessage = CartridgeBayL10n.tr("status.coresNoneInstalled", "尚未安装任何 RetroArch 核心，请先下载。")
            return
        }
        runBatchCoreDownloads(cores: installed, isUpdate: true)
    }

    private func runBatchCoreDownloads(cores: [RetroArchCoreCheckResult], isUpdate: Bool) {
        guard !isBatchDownloadingCores, downloadingCoreFilename == nil else { return }

        let targetDir = makeBIOSAuditService()
            .retroArchCoreDirectories(findRules: findRules)
            .first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/RetroArch/cores", isDirectory: true)

        let actionVerb = isUpdate
            ? CartridgeBayL10n.tr("status.coreVerbUpdate", "更新")
            : CartridgeBayL10n.tr("status.coreVerbDownload", "下载")

        isBatchDownloadingCores = true
        batchCoreDownloadTask = Task {
            let downloader = RetroArchCoreDownloader()
            var succeeded = 0
            var failures: [String] = []

            for (index, core) in cores.enumerated() {
                if Task.isCancelled { break }
                downloadingCoreFilename = core.coreFilename
                batchCoreDownloadProgressText = CartridgeBayL10n.fmt(
                    "status.coreBatchActionProgress",
                    "正在%@核心 (%d/%d)：%@…",
                    actionVerb,
                    index + 1,
                    cores.count,
                    core.displayName
                )
                do {
                    try await downloader.download(coreFilename: core.coreFilename, into: targetDir)
                    succeeded += 1
                    biosAuditRevision += 1
                } catch {
                    failures.append("\(core.displayName) (\(core.coreFilename))：\(error.localizedDescription)")
                }
            }

            let wasCancelled = Task.isCancelled
            downloadingCoreFilename = nil
            isBatchDownloadingCores = false
            batchCoreDownloadProgressText = nil
            batchCoreDownloadTask = nil

            if wasCancelled {
                statusMessage = CartridgeBayL10n.fmt("status.coreBatchActionCancelled", "已停止批量%@核心：已完成 %d 个", actionVerb, succeeded)
            } else if failures.isEmpty {
                statusMessage = CartridgeBayL10n.fmt("status.coreBatchActionDone", "批量%@完成：已处理 %d 个 RetroArch 核心", actionVerb, succeeded)
            } else {
                statusMessage = CartridgeBayL10n.fmt("status.coreBatchActionPartial", "核心%@完成：成功 %d 个，失败 %d 个", actionVerb, succeeded, failures.count)
                alertMessage = failures.joined(separator: "\n")
            }
        }
    }

    func cancelBatchCoreDownload() {
        batchCoreDownloadTask?.cancel()
    }

    var isRetroArchAssetsInstalled: Bool {
        _ = biosAuditRevision
        return RetroArchCoreDownloader().isAssetsInstalled()
    }

    func downloadRetroArchAssets() {
        guard !isDownloadingRetroArchAssets else { return }
        isDownloadingRetroArchAssets = true
        retroArchAssetsProgressText = CartridgeBayL10n.tr("status.retroarchAssetsPreparing", "正在准备下载 RetroArch 官方素材包…")

        let downloader = RetroArchCoreDownloader()
        retroArchAssetsTask = Task {
            do {
                try await downloader.downloadAllAssetBundles { progressText in
                    self.reportRetroArchAssetsProgress(progressText)
                }
                EmulatorConfigSyncService().syncRetroArchLanguage()
                biosAuditRevision += 1
                isDownloadingRetroArchAssets = false
                retroArchAssetsProgressText = nil
                retroArchAssetsTask = nil
                statusMessage = CartridgeBayL10n.tr("status.retroarchAssetsDone", "RetroArch 官方素材包、中文字体与手柄配置已下载完成")
            } catch {
                isDownloadingRetroArchAssets = false
                retroArchAssetsProgressText = nil
                retroArchAssetsTask = nil
                alertMessage = CartridgeBayL10n.fmt("alert.retroarchAssetsFailed", "下载 RetroArch 素材包失败：%@", error.localizedDescription)
            }
        }
    }

    func cancelRetroArchAssetsDownload() {
        retroArchAssetsTask?.cancel()
        isDownloadingRetroArchAssets = false
        retroArchAssetsProgressText = nil
    }

    private nonisolated func reportRetroArchAssetsProgress(_ progressText: String) {
        Task { @MainActor in
            self.retroArchAssetsProgressText = progressText
        }
    }

    func launchRetroArchApp() {
        guard let descriptor = EmulatorCatalog.descriptor(id: "retroarch") else { return }
        let status = makeEmulatorUpdateChecker().inspectLocal(descriptor: descriptor)
        if let appURL = status.installedAppURL {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: appURL, configuration: config)
        } else {
            NSWorkspace.shared.open(descriptor.homepageURL)
        }
    }

    // MARK: - Setup Wizard & Portable Mode

    var bundledAppsDirectory: URL? {
        BundledAppsLocator.defaultDirectory
    }

    var isESDEBundled: Bool {
        BundledAppsLocator.isBundledApp(paths.esdeAppURL, in: bundledAppsDirectory)
    }

    var isESDEInstalled: Bool {
        FileManager.default.fileExists(atPath: paths.esdeAppURL.path)
    }

    var effectiveEmulatorsInstallDirectory: URL {
        if let emuDir = paths.emulatorsDirectory {
            return emuDir
        }
        return EmulatorInstaller().preferredApplicationsDirectory()
    }

    var effectiveEmulatorSearchDirectories: [URL] {
        var dirs: [URL] = []
        if let bundled = bundledAppsDirectory {
            dirs.append(bundled)
        }
        if let emuDir = paths.emulatorsDirectory {
            dirs.append(emuDir)
        }
        dirs.append(contentsOf: FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask))
        dirs.append(contentsOf: FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask))

        var unique: [URL] = []
        var seen: Set<String> = []
        for dir in dirs {
            let path = dir.standardizedFileURL.path
            if seen.insert(path).inserted {
                unique.append(dir.standardizedFileURL)
            }
        }
        return unique
    }

    func makeLaunchCommandBuilder() -> LaunchCommandBuilder {
        var extraDirs: [URL] = []
        if let bundled = bundledAppsDirectory {
            extraDirs.append(bundled)
        }
        if let emuDir = paths.emulatorsDirectory {
            extraDirs.append(emuDir)
        }
        return LaunchCommandBuilder(additionalAppDirectories: extraDirs)
    }

    func makeEmulatorUpdateChecker() -> EmulatorUpdateChecker {
        EmulatorUpdateChecker(searchDirectories: effectiveEmulatorSearchDirectories)
    }

    func makeEmulatorInstaller() -> EmulatorInstaller {
        EmulatorInstaller(targetDirectory: paths.emulatorsDirectory)
    }

    func makeBIOSAuditService() -> BIOSAndCoreAuditService {
        BIOSAndCoreAuditService(biosRootDirectory: paths.biosDirectory)
    }

    func presentSetupWizard() {
        refreshLocalEmulatorStatuses()
        isSetupWizardPresented = true
        if let mainWindow = NSApp.windows.first(where: { $0.title == "CartridgeBay" }) {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    func completeSetupWizard(
        mode: StorageMode,
        portableRoot: String,
        romsOverride: String,
        biosOverride: String,
        emulatorsOverride: String,
        esdeDataOverride: String,
        esdeAppOverride: String
    ) {
        let trimmedPortableRoot = portableRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        self.storageMode = mode
        self.portableRootPath = trimmedPortableRoot.isEmpty
            ? PortableWorkspaceLayout.defaultRootDirectory().path
            : trimmedPortableRoot
        self.romsPathOverride = romsOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        self.biosPathOverride = biosOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        self.emulatorsPathOverride = emulatorsOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        self.esdeDataPathOverride = esdeDataOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        self.esdeAppPathOverride = esdeAppOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        rebuildPaths()

        do {
            if mode == .portable {
                let rootURL = ESDEPaths.expandTilde(in: self.portableRootPath)
                try PortableWorkspaceLayout(rootDirectory: rootURL).ensureDirectoriesExist()
            }
            for customDir in [paths.romsDirectory, paths.esdeDataDirectory, paths.mediaDirectory, paths.biosDirectory, paths.emulatorsDirectory].compactMap({ $0 }) {
                if !FileManager.default.fileExists(atPath: customDir.path) {
                    try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
                }
            }
            if mode == .portable {
                writeDefaultPortableESDESettingsIfNeeded()
            }
        } catch {
            alertMessage = error.localizedDescription
        }

        hasCompletedSetup = true
        isSetupWizardPresented = false
        refreshLocalEmulatorStatuses()
        Task {
            await loadLibrary()
        }
    }

    private func writeDefaultPortableESDESettingsIfNeeded() {
        let settingsURL = paths.settingsFileURL
        guard !FileManager.default.fileExists(atPath: settingsURL.path) else { return }
        let settingsDir = settingsURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: settingsDir, withIntermediateDirectories: true)

        func escapeXML(_ value: String) -> String {
            value
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }

        let content = """
        <?xml version="1.0"?>
        <string name="ROMDirectory" value="\(escapeXML(paths.romsDirectory.path))" />
        <string name="MediaDirectory" value="\(escapeXML(paths.mediaDirectory.path))" />
        """
        try? content.write(to: settingsURL, atomically: true, encoding: .utf8)
    }

    // MARK: - ES-DE & Finder

    func syncESDELanguageIfWritable() {
        guard !isESDERunning, !isDemoMode else { return }
        try? ESDESettingsParser.upsertStringSetting(
            name: "ApplicationLanguage",
            value: appLanguage.esdeLanguageCode,
            at: paths.settingsFileURL
        )
    }

    func launchBigPicture() {
        Task {
            do {
                syncESDELanguageIfWritable()
                try await processMonitor.launchESDE(
                    at: paths.esdeAppURL,
                    esdeDataDirectory: paths.esdeDataDirectory,
                    portableMode: storageMode == .portable
                )
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    func revealInFinder(_ game: GameEntry) {
        guard !isDemoMode else {
            alertMessage = CartridgeBayL10n.tr("alert.demoNoFile", "演示模式下的示例游戏没有真实本地文件。")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([game.romURL])
    }

    // MARK: - Single & Batch Game Deletion

    func toggleMultiSelectMode() {
        isMultiSelectMode.toggle()
        if !isMultiSelectMode {
            multiSelectedGameIDs.removeAll()
        }
    }

    func toggleMultiSelection(for gameID: String) {
        if multiSelectedGameIDs.contains(gameID) {
            multiSelectedGameIDs.remove(gameID)
        } else {
            multiSelectedGameIDs.insert(gameID)
        }
    }

    func selectAllFilteredGamesForBatch() {
        multiSelectedGameIDs = Set(filteredGames.map(\.id))
    }

    func clearMultiSelection() {
        multiSelectedGameIDs.removeAll()
    }

    func requestDeleteGames(_ targets: [GameEntry]) {
        guard !targets.isEmpty else { return }
        guard ensureWritable() else { return }
        pendingDeleteGames = targets
        isDeleteConfirmPresented = true
    }

    func requestDeleteSelectedMultiGames() {
        let targets = games.filter { multiSelectedGameIDs.contains($0.id) }
        requestDeleteGames(targets)
    }

    func confirmDeletePendingGames() {
        let targets = pendingDeleteGames
        pendingDeleteGames = []
        isDeleteConfirmPresented = false
        guard !targets.isEmpty else { return }

        if isDemoMode {
            let ids = Set(targets.map(\.id))
            games.removeAll { ids.contains($0.id) }
            multiSelectedGameIDs.subtract(ids)
            if let current = selectedGameID, ids.contains(current) {
                selectedGameID = filteredGames.first?.id
            }
            statusMessage = CartridgeBayL10n.fmt("status.deletedGames", "已从演示库移除 %d 款游戏", targets.count)
            return
        }

        guard ensureWritable() else { return }

        do {
            let outcome = try GameDeletionService().deleteGames(
                targets,
                paths: paths,
                includeMedia: deleteMediaWithROM,
                isWriteLocked: processMonitor.writeLockState.isESDERunning
            )
            let deletedIDSet = Set(outcome.deletedGameIDs)
            for game in targets where deletedIDSet.contains(game.id) {
                Self.invalidateCache(for: game.media)
            }
            games.removeAll { deletedIDSet.contains($0.id) }
            multiSelectedGameIDs.subtract(deletedIDSet)
            if let current = selectedGameID, deletedIDSet.contains(current) {
                selectedGameID = filteredGames.first?.id
            }
            if multiSelectedGameIDs.isEmpty && isMultiSelectMode {
                isMultiSelectMode = false
            }

            if outcome.failures.isEmpty {
                statusMessage = CartridgeBayL10n.fmt(
                    "status.trashedGames",
                    "已将 %d 款游戏（%d 个 ROM 文件）移入废纸篓",
                    outcome.deletedGameIDs.count,
                    outcome.trashedROMFilesCount
                )
            } else {
                statusMessage = CartridgeBayL10n.fmt(
                    "status.trashedGamesPartial",
                    "已移入废纸篓 %d 款游戏，%d 项失败",
                    outcome.deletedGameIDs.count,
                    outcome.failures.count
                )
                alertMessage = outcome.failures.joined(separator: "\n")
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func resetPathOverrides() {
        esdeDataPathOverride = ""
        romsPathOverride = ""
        mediaPathOverride = ""
        esdeAppPathOverride = ""
        emulatorsPathOverride = ""
        biosPathOverride = ""
    }

    // MARK: - V4: Keyboard / Gamepad Navigation, App Updates & Save Sync

    var currentAppVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.8.0"
    }

    var effectiveSaveCloudRoot: URL {
        let trimmed = saveCloudRootOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return ESDEPaths.expandTilde(in: trimmed)
        }
        return SaveSyncService.defaultICloudRoot()
    }

    func navigateSelection(_ direction: NavigationDirection) {
        let list = filteredGames
        guard !list.isEmpty else { return }

        guard let currentID = selectedGameID,
              let currentIndex = list.firstIndex(where: { $0.id == currentID }) else {
            selectedGameID = list.first?.id
            return
        }

        let cols = max(1, coverGridColumnCount)
        let targetIndex: Int
        switch direction {
        case .left:
            targetIndex = max(0, currentIndex - 1)
        case .right:
            targetIndex = min(list.count - 1, currentIndex + 1)
        case .up:
            targetIndex = max(0, currentIndex - cols)
        case .down:
            targetIndex = min(list.count - 1, currentIndex + cols)
        }
        selectedGameID = list[targetIndex].id
    }

    func launchSelectedGame() {
        guard let game = selectedGame ?? filteredGames.first else { return }
        selectedGameID = game.id
        launchGame(game)
    }

    func toggleFavoriteSelectedGame() {
        guard let game = selectedGame else { return }
        toggleFavorite(for: game)
    }

    func cycleSidebarFilter(delta: Int) {
        var filters: [SidebarFilter] = [.allGames, .favorites, .recentlyPlayed]
        filters.append(contentsOf: systemsWithGames.map { .system($0.name) })
        guard !filters.isEmpty else { return }

        let currentIndex = filters.firstIndex(of: selectedFilter) ?? 0
        let count = filters.count
        let nextIndex = (currentIndex + delta % count + count) % count
        selectedFilter = filters[nextIndex]
        selectedGameID = filteredGames.first?.id
    }

    func checkForAppUpdates(userInitiated: Bool) async {
        guard !isCheckingAppUpdate else { return }
        isCheckingAppUpdate = true
        let version = currentAppVersion

        do {
            let result = try await Task.detached(priority: .utility) {
                try await AppUpdateChecker().checkForUpdate(currentVersion: version)
            }.value
            isCheckingAppUpdate = false

            switch result {
            case .updateAvailable(_, let release):
                availableAppUpdate = release
                statusMessage = CartridgeBayL10n.fmt("status.appUpdateFound", "发现新版本 %@", release.tagName)
            case .upToDate:
                availableAppUpdate = nil
                if userInitiated {
                    alertMessage = CartridgeBayL10n.fmt("alert.appUpToDate", "当前 CartridgeBay %@ 已是最新版本。", version)
                }
            }
        } catch {
            isCheckingAppUpdate = false
            if userInitiated {
                alertMessage = CartridgeBayL10n.fmt("alert.appUpdateFailed", "检查更新失败：%@", error.localizedDescription)
            }
        }
    }

    func dismissAppUpdateBanner() {
        availableAppUpdate = nil
    }

    func openSaveManager() {
        refreshSaveStatuses()
        isSaveManagerPresented = true
        if let mainWindow = NSApp.windows.first(where: { $0.title == "CartridgeBay" }) {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }

    func refreshSaveStatuses() {
        let service = SaveSyncService()
        saveStatuses = service.inspectAll(cloudRoot: effectiveSaveCloudRoot)
    }

    func enableCloudSync(for status: SaveLocationStatus) {
        do {
            try SaveSyncService().enableCloudSymlink(for: status.location, cloudRoot: effectiveSaveCloudRoot)
            refreshSaveStatuses()
            statusMessage = CartridgeBayL10n.fmt("status.cloudSyncEnabled", "已为 %@（%@）开启云同步", status.location.emulatorName, status.location.localizedCategoryTitle)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func enableAllCloudSync() {
        let targets = saveStatuses.filter {
            if case .linkedToCloud = $0.state {
                return false
            }
            return true
        }
        guard !targets.isEmpty else {
            statusMessage = CartridgeBayL10n.tr("status.cloudSyncAllAlreadyEnabled", "所有存档目录均已开启云同步。")
            return
        }

        let service = SaveSyncService()
        let cloudRoot = effectiveSaveCloudRoot
        var succeededCount = 0
        var failures: [String] = []

        for status in targets {
            do {
                try service.enableCloudSymlink(for: status.location, cloudRoot: cloudRoot)
                succeededCount += 1
            } catch {
                failures.append("\(status.location.emulatorName)（\(status.location.localizedCategoryTitle)）：\(error.localizedDescription)")
            }
        }

        refreshSaveStatuses()
        if failures.isEmpty {
            statusMessage = CartridgeBayL10n.fmt("status.cloudSyncAllEnabled", "已为全部 %d 处存档目录开启云同步", succeededCount)
        } else {
            statusMessage = CartridgeBayL10n.fmt("status.cloudSyncAllPartial", "批量开启云同步：成功 %d 处，失败 %d 处", succeededCount, failures.count)
            alertMessage = failures.joined(separator: "\n")
        }
    }

    func disableCloudSync(for status: SaveLocationStatus) {
        do {
            try SaveSyncService().disableCloudSymlink(for: status.location)
            refreshSaveStatuses()
            statusMessage = CartridgeBayL10n.fmt("status.cloudSyncDisabled", "已解除 %@ 云同步并恢复本地副本", status.location.emulatorName)
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func backupAllSaves() {
        let panel = NSOpenPanel()
        panel.title = CartridgeBayL10n.tr("saves.backupPickerTitle", "选择存档快照备份目标目录")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destRoot = panel.url else { return }

        do {
            let snapshotURL = try SaveSyncService().backupSnapshot(destinationRoot: destRoot)
            statusMessage = CartridgeBayL10n.fmt("status.saveBackupDone", "已完成存档快照备份：%@", snapshotURL.lastPathComponent)
            NSWorkspace.shared.activateFileViewerSelecting([snapshotURL])
        } catch {
            alertMessage = CartridgeBayL10n.fmt("alert.saveBackupFailed", "存档备份失败：%@", error.localizedDescription)
        }
    }

    func revealSaveFolder(_ status: SaveLocationStatus) {
        let target: URL
        switch status.state {
        case .linkedToCloud(let cloudTarget, _, _):
            target = cloudTarget
        case .localOnly:
            target = status.localURL
        case .missingLocal:
            target = status.localURL.deletingLastPathComponent()
        }
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }

    // MARK: - Helpers

    private static func invalidateCache(for media: GameMedia) {
        let urls = [
            media.coverURL,
            media.box3DURL,
            media.miximageURL,
            media.screenshotURL,
            media.titleScreenURL,
            media.marqueeURL,
            media.fanartURL
        ]
        for url in urls.compactMap({ $0 }) {
            CoverImageCache.shared.remove(for: url)
        }
    }

    private func ensureWritable() -> Bool {
        if isDemoMode {
            return true
        }
        if isESDERunning {
            alertMessage = GamelistStoreError.writeLockedByESDE.errorDescription
            return false
        }
        return true
    }

    private func recordPlaySession(for game: GameEntry, duration: TimeInterval) {
        guard !isESDERunning, !isDemoMode else { return }
        let addedMinutes = duration >= 30 ? max(1, Int(round(duration / 60))) : 0
        let currentIndex = games.firstIndex(where: { $0.id == game.id })
        let basePlayCount = currentIndex.map { games[$0].playCount } ?? game.playCount
        let baseMinutes = currentIndex.map { games[$0].gameTimeMinutes } ?? game.gameTimeMinutes

        let newPlayCount = basePlayCount + 1
        let newMinutes = baseMinutes + addedMinutes
        let now = Date()

        let update = GameMetadataUpdate { update in
            update.playCount = newPlayCount
            update.lastPlayed = now
            update.gameTimeMinutes = newMinutes
        }
        applyMetadataUpdate(update, to: game) { entry in
            entry.playCount = newPlayCount
            entry.lastPlayed = now
            entry.gameTimeMinutes = newMinutes
        }
    }

    private func applyMetadataUpdate(
        _ update: GameMetadataUpdate,
        to game: GameEntry,
        mutateLocal: (inout GameEntry) -> Void
    ) {
        if isDemoMode {
            if let index = games.firstIndex(where: { $0.id == game.id }) {
                mutateLocal(&games[index])
            }
            return
        }

        let gamelistURL = paths.gamelistURL(for: game.systemName)
        do {
            try GamelistStore.applyUpdate(
                update,
                forNormalizedPath: game.relativePath,
                defaultName: game.name,
                in: gamelistURL,
                isWriteLocked: processMonitor.writeLockState.isESDERunning
            )
            if let index = games.firstIndex(where: { $0.id == game.id }) {
                mutateLocal(&games[index])
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func rebuildPaths() {
        paths = Self.computePaths(
            storageMode: storageMode,
            portableRoot: portableRootPath,
            dataOverride: esdeDataPathOverride,
            romsOverride: romsPathOverride,
            mediaOverride: mediaPathOverride,
            appOverride: esdeAppPathOverride,
            emulatorsOverride: emulatorsPathOverride,
            biosOverride: biosPathOverride
        )
    }

    private static func computePaths(
        storageMode: StorageMode,
        portableRoot: String,
        dataOverride: String,
        romsOverride: String,
        mediaOverride: String,
        appOverride: String,
        emulatorsOverride: String,
        biosOverride: String
    ) -> ESDEPaths {
        let dataURL = dataOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: dataOverride)
        let romsURL = romsOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: romsOverride)
        let mediaURL = mediaOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: mediaOverride)
        let appURL = appOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: appOverride)
        let emulatorsURL = emulatorsOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: emulatorsOverride)
        let biosURL = biosOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : ESDEPaths.expandTilde(in: biosOverride)

        switch storageMode {
        case .portable:
            let trimmedRoot = portableRoot.trimmingCharacters(in: .whitespacesAndNewlines)
            let rootURL = trimmedRoot.isEmpty
                ? PortableWorkspaceLayout.defaultRootDirectory()
                : ESDEPaths.expandTilde(in: trimmedRoot)
            return ESDEPaths.portablePaths(
                rootDirectory: rootURL,
                overrides: ESDEPaths.DirectoryOverrides(
                    esdeData: dataURL,
                    roms: romsURL,
                    media: mediaURL,
                    esdeApp: appURL,
                    bios: biosURL,
                    emulators: emulatorsURL
                )
            )
        case .standard:
            return ESDEPaths.defaultPaths(
                esdeDataDirectoryOverride: dataURL,
                romsDirectoryOverride: romsURL,
                mediaDirectoryOverride: mediaURL,
                esdeAppURLOverride: appURL,
                biosDirectoryOverride: biosURL,
                emulatorsDirectoryOverride: emulatorsURL
            )
        }
    }
}
