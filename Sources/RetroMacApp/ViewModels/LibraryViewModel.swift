import AppKit
import Foundation
import Observation
import RetroMacCore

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
            return "名称"
        case .lastPlayed:
            return "最近游玩"
        case .playCount:
            return "游玩次数"
        case .rating:
            return "评分"
        }
    }
}

@MainActor
@Observable
final class LibraryViewModel {
    private enum DefaultsKey {
        static let esdeDataPath = "retromac.paths.esdeData"
        static let romsPath = "retromac.paths.romsOverride"
        static let mediaPath = "retromac.paths.mediaOverride"
        static let esdeAppPath = "retromac.paths.esdeApp"
        static let coverScale = "retromac.ui.coverScale"
        static let sortOrder = "retromac.ui.sortOrder"
    }

    // Configuration overrides (empty string = auto-detect from ES-DE)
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

    var paths: ESDEPaths
    var systems: [GameSystem] = []
    var games: [GameEntry] = []
    var findRules: FindRuleSet = ESFindRulesParser.builtInFallbackRules()

    var selectedFilter: SidebarFilter = .allGames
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

    let processMonitor: ESDEProcessMonitor
    let launchService: GameLaunchService

    var isESDERunning: Bool {
        processMonitor.isESDERunning
    }

    init() {
        let defaults = UserDefaults.standard
        let dataOverride = defaults.string(forKey: DefaultsKey.esdeDataPath) ?? ""
        let romsOverride = defaults.string(forKey: DefaultsKey.romsPath) ?? ""
        let mediaOverride = defaults.string(forKey: DefaultsKey.mediaPath) ?? ""
        let appOverride = defaults.string(forKey: DefaultsKey.esdeAppPath) ?? ""

        self.esdeDataPathOverride = dataOverride
        self.romsPathOverride = romsOverride
        self.mediaPathOverride = mediaOverride
        self.esdeAppPathOverride = appOverride

        let savedScale = defaults.double(forKey: DefaultsKey.coverScale)
        self.coverScale = savedScale >= 110 && savedScale <= 280 ? savedScale : 170

        let savedSort = defaults.string(forKey: DefaultsKey.sortOrder).flatMap(GameSortOrder.init(rawValue:))
        self.sortOrder = savedSort ?? .name

        self.paths = Self.computePaths(
            dataOverride: dataOverride,
            romsOverride: romsOverride,
            mediaOverride: mediaOverride,
            appOverride: appOverride
        )

        self.processMonitor = ESDEProcessMonitor()
        self.launchService = GameLaunchService()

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
            return "全部游戏"
        case .favorites:
            return "我的收藏"
        case .recentlyPlayed:
            return "最近游玩"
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

        if games.isEmpty {
            statusMessage = "未在 \(paths.romsDirectory.path) 检测到游戏 ROM"
        } else {
            statusMessage = "已加载 \(games.count) 款游戏"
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
            self.statusMessage = "ES-DE 已退出，已重新同步 gamelist.xml"
        }
    }

    func loadDemoLibrary() {
        let demo = DemoLibraryGenerator.makeDemoLibrary()
        systems = demo.systems
        games = demo.games
        isDemoMode = true
        selectedFilter = .allGames
        selectedGameID = demo.games.first?.id
        statusMessage = "演示模式：展示 12 款原创示例游戏"
    }

    func exitDemoLibrary() {
        Task {
            await loadLibrary()
        }
    }

    // MARK: - Actions

    func launchGame(_ game: GameEntry) {
        if isDemoMode {
            alertMessage = "当前处于演示模式，未关联真实 ROM 文件。请先配置本地 ROM 目录。"
            return
        }
        if isESDERunning {
            alertMessage = "ES-DE 正在运行中。为避免数据覆盖，请先退出 ES-DE 后再从桌面端启动游戏。"
            return
        }
        guard let system = system(named: game.systemName) else {
            alertMessage = "未找到机种 '\(game.systemName)' 的启动配置。"
            return
        }

        let builder = LaunchCommandBuilder()
        do {
            let command = try builder.build(
                for: game,
                system: system,
                findRules: findRules,
                paths: paths
            )
            try launchService.launch(game: game, command: command) { [weak self] endedGame, elapsed in
                self?.recordPlaySession(for: endedGame, duration: elapsed)
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func toggleFavorite(for game: GameEntry) {
        guard ensureWritable() else { return }
        let newValue = !game.isFavorite
        let update = GameMetadataUpdate(isFavorite: newValue)
        applyMetadataUpdate(update, to: game) { entry in
            entry.isFavorite = newValue
        }
    }

    func setAltEmulator(_ label: String?, for game: GameEntry) {
        guard ensureWritable() else { return }
        let normalized = (label?.isEmpty == false) ? label : nil
        let update = GameMetadataUpdate(
            altEmulator: normalized,
            clearAltEmulator: normalized == nil
        )
        applyMetadataUpdate(update, to: game) { entry in
            entry.altEmulator = normalized
        }
    }

    func launchBigPicture() {
        Task {
            do {
                try await processMonitor.launchESDE(at: paths.esdeAppURL)
            } catch {
                alertMessage = error.localizedDescription
            }
        }
    }

    func revealInFinder(_ game: GameEntry) {
        guard !isDemoMode else {
            alertMessage = "演示模式下的示例游戏没有真实本地文件。"
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([game.romURL])
    }

    func resetPathOverrides() {
        esdeDataPathOverride = ""
        romsPathOverride = ""
        mediaPathOverride = ""
        esdeAppPathOverride = ""
    }

    // MARK: - Helpers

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

        let update = GameMetadataUpdate(
            playCount: newPlayCount,
            lastPlayed: now,
            gameTimeMinutes: newMinutes
        )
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
            dataOverride: esdeDataPathOverride,
            romsOverride: romsPathOverride,
            mediaOverride: mediaPathOverride,
            appOverride: esdeAppPathOverride
        )
    }

    private static func computePaths(
        dataOverride: String,
        romsOverride: String,
        mediaOverride: String,
        appOverride: String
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

        return ESDEPaths.defaultPaths(
            esdeDataDirectoryOverride: dataURL,
            romsDirectoryOverride: romsURL,
            mediaDirectoryOverride: mediaURL,
            esdeAppURLOverride: appURL
        )
    }
}
