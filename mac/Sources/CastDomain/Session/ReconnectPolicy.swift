import Foundation

/// When a lost session is tried again (docs/architecture.md "Resilience (T7.3)"): after each
/// delay in turn, then every `steadyDelayMs`, while the attempt is due within `windowMs` of the loss.
public struct ReconnectPolicy: Sendable, Equatable {
    /// 0.5 s, then 1, 2, 4, 8 s, then every 10 s, for at most 2 minutes.
    public static let standard = ReconnectPolicy(
        delaysMs: [500, 1_000, 2_000, 4_000, 8_000], steadyDelayMs: 10_000, windowMs: 120_000)

    public let delaysMs: [Int64]
    public let steadyDelayMs: Int64
    public let windowMs: Int64

    public init(delaysMs: [Int64], steadyDelayMs: Int64, windowMs: Int64) {
        self.delaysMs = delaysMs
        self.steadyDelayMs = steadyDelayMs
        self.windowMs = windowMs
    }

    /// When the next attempt is due, counted from `now` (the loss, or the end of the last failed
    /// attempt), or nil when it would fall after the window that began at `lostAt`. Exactly at the
    /// end of the window is still in time.
    public func nextAttemptAt(failedAttempts: Int, now: Int64, lostAt: Int64) -> Int64? {
        let delay = failedAttempts < delaysMs.count ? delaysMs[failedAttempts] : steadyDelayMs
        let due = now + delay
        return due - lostAt > windowMs ? nil : due
    }

    /// Whether a live (ready or streaming) session that ended this way is tried again.
    public static func retries(after loss: LinkLoss) -> Bool {
        switch loss {
        case .heartbeatTimeout, .connectionDropped, .networkChanged: return true
        // ADR-007: BYE user means the person at the TV left the app on purpose.
        case .bye(let reason): return !reason.isVerdict && reason != .busy && reason != .user
        case .mirroringFailed, .malformedFrame: return false
        }
    }

    /// Whether a running retry goes on after the TV answered an attempt with BYE `reason`.
    public static func keepsRetrying(afterAttemptBye reason: ByeReason) -> Bool {
        !reason.isVerdict
    }
}

/// How a live session ended without the user asking for it.
public enum LinkLoss: Sendable, Equatable {
    /// No frame from the TV for 3 s (docs/protocol.md §2.3).
    case heartbeatTimeout
    /// The control connection closed or broke without a BYE.
    case connectionDropped
    /// The Mac's active network path changed.
    case networkChanged
    case bye(ByeReason)
    /// Capture, encoding or the UDP sender failed on this Mac.
    case mirroringFailed
    /// The TV sent a frame this Mac could not read.
    case malformedFrame
}

private extension ByeReason {
    /// The TV's answer about this Mac itself, which trying again does not change.
    var isVerdict: Bool {
        self == .versionMismatch || self == .pairingFailed
    }
}
