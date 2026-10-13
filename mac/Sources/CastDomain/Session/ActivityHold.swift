import Foundation

/// Keeps the system from napping this app (T8.5): App Nap throttles the timers of a menu bar app
/// with no window, which delays PING, the heartbeat and retry attempts, and the encoder's frames.
public protocol ActivityAssertion: Sendable {
    /// Called once when the assertion is needed; it is held until `end`.
    func begin()
    func end()
}

public enum ActivityChange: Sendable, Equatable {
    case begin
    case end
}

/// Whether the assertion is held: while streaming, and while a lost session is retried (its
/// attempts are timed), but not while the Mac sleeps.
public struct ActivityHold: Sendable {
    public private(set) var isHeld = false

    public init() {}

    /// What to do with the assertion now that the session is in `state`, or nil to leave it.
    public mutating func update(for state: SenderState) -> ActivityChange? {
        let wanted = Self.wants(state)
        guard wanted != isHeld else { return nil }
        isHeld = wanted
        return wanted ? .begin : .end
    }

    private static func wants(_ state: SenderState) -> Bool {
        switch state {
        case .streaming: return true
        case .reconnecting(let retry): return retry.phase != .asleep
        default: return false
        }
    }
}
