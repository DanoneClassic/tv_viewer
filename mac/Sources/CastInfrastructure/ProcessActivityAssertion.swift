import CastDomain
import Foundation

/// The real `ActivityAssertion` (T8.5): a `ProcessInfo` activity, so App Nap does not throttle the
/// session's timers or the capture while mirroring. The token is kept until `end`.
/// Unchecked Sendable: `token` is only touched under `lock`.
public final class ProcessActivityAssertion: ActivityAssertion, @unchecked Sendable {
    public static let options: ProcessInfo.ActivityOptions = [.userInitiated, .latencyCritical, .idleSystemSleepDisabled]
    private static let reason = "Mirroring the screen to a TV"

    private let lock = NSLock()
    private var token: (any NSObjectProtocol)?

    public init() {}

    public var isHeld: Bool { lock.withLock { token != nil } }

    public func begin() {
        lock.withLock {
            guard token == nil else { return }
            token = ProcessInfo.processInfo.beginActivity(options: Self.options, reason: Self.reason)
        }
    }

    public func end() {
        lock.withLock {
            guard let held = token else { return }
            ProcessInfo.processInfo.endActivity(held)
            token = nil
        }
    }
}
