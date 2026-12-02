import CastDomain
import Foundation

/// A `SleepingClock` the test moves by hand: a sleeper wakes once the clock was set or advanced
/// to its deadline (at once if the deadline already passed), and a cancelled sleep throws.
public final class FakeSleepingClock: SleepingClock, @unchecked Sendable {
    private struct Sleeper {
        let deadlineMs: Int64
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Int64
    private var sleepers: [UUID: Sleeper] = [:]

    public init(startMs: Int64 = 0) {
        current = startMs
    }

    public func nowMs() -> Int64 {
        lock.withLock { current }
    }

    /// Sleeps not yet woken or cancelled.
    public var pendingSleeps: Int {
        lock.withLock { sleepers.count }
    }

    public func set(ms: Int64) {
        let due = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
            current = ms
            let woken = sleepers.filter { $0.value.deadlineMs <= ms }
            for id in woken.keys { sleepers[id] = nil }
            return woken.values.map(\.continuation)
        }
        due.forEach { $0.resume() }
    }

    public func advance(byMs delta: Int64) {
        set(ms: nowMs() + delta)
    }

    public func sleep(untilMs deadlineMs: Int64) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let resumeNow = lock.withLock { () -> Error?? in
                    if Task.isCancelled { return .some(CancellationError()) }
                    if current >= deadlineMs { return .some(nil) }
                    sleepers[id] = Sleeper(deadlineMs: deadlineMs, continuation: continuation)
                    return .none
                }
                switch resumeNow {
                case .some(.some(let error)): continuation.resume(throwing: error)
                case .some(.none): continuation.resume()
                case .none: break
                }
            }
        } onCancel: {
            let cancelled = lock.withLock { sleepers.removeValue(forKey: id) }
            cancelled?.continuation.resume(throwing: CancellationError())
        }
    }
}
