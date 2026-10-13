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
}
