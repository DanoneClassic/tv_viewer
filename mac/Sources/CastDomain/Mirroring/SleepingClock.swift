import Foundation

/// The sender's monotonic clock, which can also wait: the keyframe hold-off (docs/protocol.md
/// §5.4) fires on it. The domain never sleeps on a real clock; the app injects one.
public protocol SleepingClock: MonotonicClock {
    /// Returns once `nowMs()` reached `deadlineMs` (at once if it already has); throws
    /// `CancellationError` when the waiting task is cancelled.
    func sleep(untilMs deadlineMs: Int64) async throws
}
