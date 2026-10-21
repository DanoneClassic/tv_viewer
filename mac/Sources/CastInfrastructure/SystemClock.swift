import CastDomain
import Dispatch

/// The real `SleepingClock`: the uptime counter, which wall-clock changes never set back.
public struct SystemClock: SleepingClock {
    public init() {}

    public func nowMs() -> Int64 {
        Self.milliseconds(fromNanoseconds: DispatchTime.now().uptimeNanoseconds)
    }

    /// Sleeps in steps, because the uptime counter and the task clock may not tick alike.
    public func sleep(untilMs deadlineMs: Int64) async throws {
        try Task.checkCancellation()
        var remainingMs = deadlineMs - nowMs()
        while remainingMs > 0 {
            try await Task.sleep(for: .milliseconds(remainingMs))
            remainingMs = deadlineMs - nowMs()
        }
    }

    static func milliseconds(fromNanoseconds nanoseconds: UInt64) -> Int64 {
        Int64(nanoseconds / 1_000_000)
    }
}
