import CastDomain
import Dispatch

/// The real `MonotonicClock`: the uptime counter, which wall-clock changes never set back.
public struct SystemClock: MonotonicClock {
    public init() {}

    public func nowMs() -> Int64 {
        Self.milliseconds(fromNanoseconds: DispatchTime.now().uptimeNanoseconds)
    }

    static func milliseconds(fromNanoseconds nanoseconds: UInt64) -> Int64 {
        Int64(nanoseconds / 1_000_000)
    }
}
