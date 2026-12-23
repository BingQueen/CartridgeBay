import Foundation
import Observation
import CartridgeBayCore

/// Launches external standalone emulators via `Foundation.Process` and reports session duration
/// when the emulator terminates. Captures a bounded tail of stderr to surface immediate launch failures.
@MainActor
@Observable
final class GameLaunchService {
    private static let maxCapturedStderrBytes = 8192
    private static let immediateFailureWindow: TimeInterval = 15

    private final class StderrBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private let limit: Int

        init(limit: Int) {
            self.limit = limit
        }

        func append(_ chunk: Data) {
            guard !chunk.isEmpty else { return }
            lock.lock()
            data.append(chunk)
            if data.count > limit {
                data.removeFirst(data.count - limit)
            }
            lock.unlock()
        }

        func string() -> String {
            lock.lock()
            let snapshot = data
            lock.unlock()
            return String(decoding: snapshot, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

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
        onSessionEnded: @escaping @MainActor (_ game: GameEntry, _ duration: TimeInterval) -> Void,
        onLaunchFailed: (@MainActor (_ game: GameEntry, _ message: String) -> Void)? = nil
    ) throws {
        guard runningGameID == nil else {
            throw NSError(
                domain: "CartridgeBay.Launcher",
                code: 409,
                userInfo: [NSLocalizedDescriptionKey: CartridgeBayL10n.tr("error.launch.alreadyRunning", "已有其他游戏正在运行中。")]
            )
        }

        let process = Process()
        process.executableURL = command.executableURL
        process.arguments = command.arguments
        if let workingDirectoryURL = command.workingDirectoryURL {
            process.currentDirectoryURL = workingDirectoryURL
        }

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        let stderrBuffer = StderrBuffer(limit: Self.maxCapturedStderrBytes)
        let drainGroup = DispatchGroup()
        drainGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let handle = stderrPipe.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty {
                    break
                }
                stderrBuffer.append(chunk)
            }
            try? handle.close()
            drainGroup.leave()
        }

        let startDate = Date()
        let gameSnapshot = game
        let emulatorLabel = command.emulatorLabel

        process.terminationHandler = { [weak self] finishedProcess in
            let elapsed = Date().timeIntervalSince(startDate)
            let exitReason = finishedProcess.terminationReason
            let exitCode = finishedProcess.terminationStatus
            _ = drainGroup.wait(timeout: .now() + .seconds(1))
            let stderrText = stderrBuffer.string()

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeProcess = nil
                self.runningGameID = nil
                self.runningEmulatorLabel = nil

                if exitReason == .exit && exitCode != 0 && elapsed < Self.immediateFailureWindow {
                    let message: String
                    if stderrText.isEmpty {
                        message = CartridgeBayL10n.fmt(
                            "error.launch.exitedNonZero",
                            "%@ 启动后异常退出（退出码 %d）。",
                            emulatorLabel,
                            exitCode
                        )
                    } else {
                        let tail = String(stderrText.suffix(600))
                        message = CartridgeBayL10n.fmt(
                            "error.launch.exitedWithDetail",
                            "%@ 启动后异常退出（退出码 %d）：\n%@",
                            emulatorLabel,
                            exitCode,
                            tail
                        )
                    }
                    if let onLaunchFailed {
                        onLaunchFailed(gameSnapshot, message)
                    } else {
                        onSessionEnded(gameSnapshot, elapsed)
                    }
                    return
                }

                onSessionEnded(gameSnapshot, elapsed)
            }
        }

        do {
            try process.run()
        } catch {
            try? stderrPipe.fileHandleForWriting.close()
            throw error
        }
        activeProcess = process
        runningGameID = game.id
        runningEmulatorLabel = command.emulatorLabel
    }
}
