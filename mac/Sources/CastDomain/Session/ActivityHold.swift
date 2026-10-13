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

/// Whether the assertion is held: while connected (PING and the heartbeat are timed), while
/// streaming, and while a lost session is retried (its attempts are timed), but not while the Mac sleeps.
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
        if case .ready = state { return true }
        return state.streamsOrRetries
    }
}

extension SenderState {
    /// A stream runs, or a lost one is being retried while the Mac is awake: what a switched
    /// display mode (T8.7) is kept for.
    var streamsOrRetries: Bool {
        switch self {
        case .streaming: return true
        case .reconnecting(let retry): return retry.phase != .asleep
        default: return false
        }
    }
}
