import AppKit
import CastDomain
import Foundation

/// `SystemPowerEvents` over NSWorkspace's sleep and wake notifications. A thin shell: what sleep
/// and wake mean for the session is decided in `SenderSession`. Each `events()` observes until its
/// stream is dropped.
public struct WorkspacePowerEvents: SystemPowerEvents {
    private let center: NotificationCenter
    private let sleep = NSWorkspace.willSleepNotification
    private let wake = NSWorkspace.didWakeNotification

    /// Reads the workspace's notification center, which AppKit hands out on the main actor.
    @MainActor public init() {
        center = NSWorkspace.shared.notificationCenter
    }

    public func events() -> AsyncStream<PowerEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: PowerEvent.self)
        let observers = Observers(center: center, tokens: [
            center.addObserver(forName: sleep, object: nil, queue: nil) { _ in continuation.yield(.willSleep) },
            center.addObserver(forName: wake, object: nil, queue: nil) { _ in continuation.yield(.didWake) },
        ])
        continuation.onTermination = { _ in observers.remove() }
        return stream
    }
}

/// Observer tokens are not Sendable; they are only handed back to the center that issued them.
private final class Observers: @unchecked Sendable {
    private let center: NotificationCenter
    private let tokens: [any NSObjectProtocol]

    init(center: NotificationCenter, tokens: [any NSObjectProtocol]) {
        self.center = center
        self.tokens = tokens
    }

    func remove() {
        tokens.forEach { center.removeObserver($0) }
    }
}
