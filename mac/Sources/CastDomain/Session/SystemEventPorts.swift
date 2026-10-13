import Foundation

/// The Mac going to sleep or waking up.
public enum PowerEvent: Sendable, Equatable {
    case willSleep
    case didWake

    /// What the session hears about it.
    var sessionEvent: SenderEvent {
        switch self {
        case .willSleep: return .systemWillSleep
        case .didWake: return .systemDidWake
        }
    }
}

/// Reports sleep and wake, in order (docs/architecture.md "Resilience (T7.3)").
public protocol SystemPowerEvents: Sendable {
    func events() -> AsyncStream<PowerEvent>
}

/// Reports every update of the Mac's active network path, noise included; `NetworkChangeDetector`
/// (inside the session) decides what is a change.
public protocol NetworkPathEvents: Sendable {
    func paths() -> AsyncStream<NetworkPath>
}
