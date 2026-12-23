import AppKit
import Foundation
import Observation
import CartridgeBayCore

/// Monitors `ES-DE.app` lifecycle via `NSWorkspace` notifications to enforce the `gamelist.xml`
/// write lock and smoothly hand focus back and forth between desktop and Big Picture mode.
@MainActor
@Observable
final class ESDEProcessMonitor {
    var isESDERunning: Bool = false

    let writeLockState: WriteLockState
    var onESDETerminated: (() -> Void)?

    @ObservationIgnored
    private var launchedFromCartridgeBay: Bool = false
    @ObservationIgnored
    private var launchObserver: NSObjectProtocol?
    @ObservationIgnored
    private var terminateObserver: NSObjectProtocol?

    init(writeLockState: WriteLockState = WriteLockState()) {
        self.writeLockState = writeLockState
        refreshInitialState()
        registerObservers()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        if let launchObserver {
            center.removeObserver(launchObserver)
        }
        if let terminateObserver {
            center.removeObserver(terminateObserver)
        }
    }

    func launchESDE(
        at appURL: URL,
        esdeDataDirectory: URL? = nil,
        portableMode: Bool = false
    ) async throws {
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            throw NSError(
                domain: "CartridgeBay.ESDE",
                code: 404,
                userInfo: [
                    NSLocalizedDescriptionKey: "ES-DE.app was not found at \(appURL.path). Configure its path in Settings or Setup Wizard."
                ]
            )
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if portableMode, let esdeDataDirectory {
            config.environment = ["ESDE_APPDATA_DIR": esdeDataDirectory.path]
        }
        _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)

        launchedFromCartridgeBay = true
        setRunning(true)
        NSApp.hide(nil)
    }

    func refreshInitialState() {
        let running = NSWorkspace.shared.runningApplications.contains(where: Self.isESDEApplication)
        setRunning(running)
    }

    private func registerObservers() {
        let center = NSWorkspace.shared.notificationCenter

        launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            guard Self.isESDEApplication(app) else { return }
            Task { @MainActor [weak self] in
                self?.setRunning(true)
            }
        }

        terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            guard Self.isESDEApplication(app) else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let stillRunning = NSWorkspace.shared.runningApplications.contains(where: Self.isESDEApplication)
                self.setRunning(stillRunning)
                guard !stillRunning else { return }

                self.onESDETerminated?()

                if self.launchedFromCartridgeBay {
                    self.launchedFromCartridgeBay = false
                    NSApp.unhide(nil)
                    NSApp.activate()
                }
            }
        }
    }

    private func setRunning(_ running: Bool) {
        isESDERunning = running
        writeLockState.isESDERunning = running
    }

    nonisolated static func isESDEApplication(_ app: NSRunningApplication) -> Bool {
        if let bundleURL = app.bundleURL,
           bundleURL.lastPathComponent.caseInsensitiveCompare("ES-DE.app") == .orderedSame {
            return true
        }
        if let bundleID = app.bundleIdentifier?.lowercased(),
           bundleID.contains("es-de") || bundleID.contains("es_de") {
            return true
        }
        if let name = app.localizedName,
           name.caseInsensitiveCompare("ES-DE") == .orderedSame {
            return true
        }
        return false
    }
}
