import Foundation

/// Thread-safe write-lock flag reflecting whether ES-DE is currently running.
/// When locked, `gamelist.xml` modifications must be refused to prevent data loss.
public final class WriteLockState: @unchecked Sendable {
    private let lock = NSLock()
    private var lockedState: Bool

    public init(isESDERunning: Bool = false) {
        self.lockedState = isESDERunning
    }

    public var isESDERunning: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return lockedState
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            lockedState = newValue
        }
    }
}
