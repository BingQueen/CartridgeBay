import AppKit
import Foundation
import GameController
import Observation
import CartridgeBayCore

enum NavigationDirection: Sendable {
    case left
    case right
    case up
    case down
}

/// Listens to connected gamepads via Apple's `GameController` framework to let users browse
/// the desktop cover wall with a controller when CartridgeBay is foregrounded and idle.
@MainActor
@Observable
final class GamepadNavigationService {
    var connectedControllerNames: [String] = []

    var isControllerConnected: Bool {
        !connectedControllerNames.isEmpty
    }

    var shouldAcceptInput: (() -> Bool)?
    var onNavigate: ((NavigationDirection) -> Void)?
    var onConfirm: (() -> Void)?
    var onToggleFavorite: (() -> Void)?
    var onPreviousFilter: (() -> Void)?
    var onNextFilter: (() -> Void)?
    var onLaunchBigPicture: (() -> Void)?

    @ObservationIgnored
    private var lastDirectionTime: Date = .distantPast
    @ObservationIgnored
    private var connectObserver: NSObjectProtocol?
    @ObservationIgnored
    private var disconnectObserver: NSObjectProtocol?

    private let directionDebounceInterval: TimeInterval = 0.18
    private let thumbstickThreshold: Float = 0.55

    init() {
        refreshConnectedControllers()
        registerObservers()
    }

    deinit {
        let center = NotificationCenter.default
        if let connectObserver {
            center.removeObserver(connectObserver)
        }
        if let disconnectObserver {
            center.removeObserver(disconnectObserver)
        }
    }

    private func registerObservers() {
        let center = NotificationCenter.default

        connectObserver = center.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshConnectedControllers()
            }
        }

        disconnectObserver = center.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshConnectedControllers()
            }
        }
    }

    private func refreshConnectedControllers() {
        let controllers = GCController.controllers()
        connectedControllerNames = controllers.map { controller in
            controller.vendorName ?? CartridgeBayL10n.tr("gamepad.defaultName", "手柄")
        }
        for controller in controllers {
            configure(controller)
        }
    }

    private func configure(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }

        gamepad.dpad.valueChangedHandler = { [weak self] _, xValue, yValue in
            Task { @MainActor [weak self] in
                self?.handleAxisInput(x: xValue, y: yValue)
            }
        }

        gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
            Task { @MainActor [weak self] in
                self?.handleAxisInput(x: xValue, y: yValue)
            }
        }

        gamepad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                guard self?.canAcceptInput() == true else { return }
                self?.onConfirm?()
            }
        }

        gamepad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                guard self?.canAcceptInput() == true else { return }
                self?.onToggleFavorite?()
            }
        }

        gamepad.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                guard self?.canAcceptInput() == true else { return }
                self?.onPreviousFilter?()
            }
        }

        gamepad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                guard self?.canAcceptInput() == true else { return }
                self?.onNextFilter?()
            }
        }

        gamepad.buttonHome?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in
                guard self?.canAcceptInput() == true else { return }
                self?.onLaunchBigPicture?()
            }
        }
    }

    private func handleAxisInput(x: Float, y: Float) {
        guard canAcceptInput() else { return }

        let direction: NavigationDirection?
        if abs(x) >= abs(y) {
            if x > thumbstickThreshold {
                direction = .right
            } else if x < -thumbstickThreshold {
                direction = .left
            } else {
                direction = nil
            }
        } else {
            if y > thumbstickThreshold {
                direction = .up
            } else if y < -thumbstickThreshold {
                direction = .down
            } else {
                direction = nil
            }
        }

        guard let direction else { return }
        let now = Date()
        guard now.timeIntervalSince(lastDirectionTime) >= directionDebounceInterval else { return }
        lastDirectionTime = now
        onNavigate?(direction)
    }

    private func canAcceptInput() -> Bool {
        guard NSApp.isActive else { return false }
        return shouldAcceptInput?() ?? true
    }
}
