import Foundation
import Observation
import RetroMacCore

/// Launches external standalone emulators via `Foundation.Process` and reports session duration
/// when the emulator terminates.
@MainActor
@Observable
final class GameLaunchService {
    var runningGameID: String?
    var runningEmulatorLabel: String?

    @ObservationIgnored
    private var activeProcess: Process?

    var isLaunchingOrRunning: Bool {
        runningGameID != nil
    }

    func launch(
        game: GameEntry,
        command: LaunchCommand,
        onSessionEnded: @escaping @MainActor (_ game: GameEntry, _ duration: TimeInterval) -> Void
    ) throws {
        guard runningGameID == nil else {
            throw NSError(
                domain: "RetroMac.Launcher",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: "Another game session is already running."]
            )
        }

        let process = Process()
        process.executableURL = command.executableURL
        process.arguments = command.arguments
        if let workingDirectoryURL = command.workingDirectoryURL {
            process.currentDirectoryURL = workingDirectoryURL
        }

        let startDate = Date()
        let gameSnapshot = game

        process.terminationHandler = { [weak self] _ in
            let elapsed = Date().timeIntervalSince(startDate)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeProcess = nil
                self.runningGameID = nil
                self.runningEmulatorLabel = nil
                onSessionEnded(gameSnapshot, elapsed)
            }
        }

        try process.run()
        activeProcess = process
        runningGameID = game.id
        runningEmulatorLabel = command.emulatorLabel
    }
}
