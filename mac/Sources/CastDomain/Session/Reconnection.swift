import Foundation

/// A live session that was lost and is being tried again (docs/architecture.md "Resilience (T7.3)").
public struct Reconnection: Sendable, Equatable {
    /// The TV the lost session was connected to; every attempt goes to its endpoint.
    public let tv: TVDevice
    /// The lost session was streaming, so a successful attempt streams again.
    public let wasStreaming: Bool
    public let phase: ReconnectPhase
    /// When the retry window began.
    let lostAt: Int64
    let failedAttempts: Int
    /// When the current attempt opened its connection (meaningful while `phase` is `connecting`).
    let attemptOpenedAt: Int64
    /// How the session ends when no attempt succeeds: the failure the loss stood for, or nil for idle.
    let outcome: SessionFailure?

    /// The retry after a loss at `now`, waiting for its first attempt; nil if the policy allows none.
    init?(tv: TVDevice, wasStreaming: Bool, outcome: SessionFailure?, lostAt now: Int64, policy: ReconnectPolicy) {
        let lost = Reconnection(tv: tv, wasStreaming: wasStreaming, phase: .asleep, lostAt: now, failedAttempts: 0, outcome: outcome)
        guard let waiting = lost.waiting(failedAttempts: 0, now: now, policy: policy) else { return nil }
        self = waiting
    }

    /// A stream to `tv` paused by sleep; it is retried after the wake and ends idle if that fails.
    init(asleepWith tv: TVDevice) {
        self.init(tv: tv, wasStreaming: true, phase: .asleep, lostAt: 0, failedAttempts: 0, outcome: nil)
    }

    /// This retry from the start: its first attempt and its window counted from `now`.
    func restarted(at now: Int64, policy: ReconnectPolicy) -> Reconnection? {
        Reconnection(tv: tv, wasStreaming: wasStreaming, outcome: outcome, lostAt: now, policy: policy)
    }

    /// This retry with its back-off from the start at `now`, in the same window; nil once it is over.
    func rescheduled(at now: Int64, policy: ReconnectPolicy) -> Reconnection? {
        waiting(failedAttempts: 0, now: now, policy: policy)
    }

    /// The retry after an attempt failed at `now`, waiting for the next one; nil once the window is over.
    func afterFailedAttempt(at now: Int64, policy: ReconnectPolicy) -> Reconnection? {
        waiting(failedAttempts: failedAttempts + 1, now: now, policy: policy)
    }

    func asleep() -> Reconnection { with(.asleep) }

    func connecting(at now: Int64) -> Reconnection { with(.connecting, attemptOpenedAt: now) }

    func handshaking(at now: Int64) -> Reconnection { with(.handshaking(helloSentAt: now)) }

    /// Waiting for the attempt the policy schedules after `failedAttempts`; nil once the window is over.
    private func waiting(failedAttempts: Int, now: Int64, policy: ReconnectPolicy) -> Reconnection? {
        guard let due = policy.nextAttemptAt(failedAttempts: failedAttempts, now: now, lostAt: lostAt) else { return nil }
        return with(.waiting(untilMs: due), failedAttempts: failedAttempts)
    }

    private func with(_ phase: ReconnectPhase, failedAttempts: Int? = nil, attemptOpenedAt: Int64? = nil) -> Reconnection {
        Reconnection(
            tv: tv, wasStreaming: wasStreaming, phase: phase, lostAt: lostAt,
            failedAttempts: failedAttempts ?? self.failedAttempts, outcome: outcome,
            attemptOpenedAt: attemptOpenedAt ?? self.attemptOpenedAt)
    }

    private init(
        tv: TVDevice, wasStreaming: Bool, phase: ReconnectPhase, lostAt: Int64, failedAttempts: Int, outcome: SessionFailure?,
        attemptOpenedAt: Int64 = 0
    ) {
        self.tv = tv
        self.wasStreaming = wasStreaming
        self.phase = phase
        self.lostAt = lostAt
        self.failedAttempts = failedAttempts
        self.outcome = outcome
        self.attemptOpenedAt = attemptOpenedAt
    }
}

/// Where a retry stands.
public enum ReconnectPhase: Sendable, Equatable {
    /// The next attempt starts at `untilMs`.
    case waiting(untilMs: Int64)
    /// An attempt is opening its control connection.
    case connecting
    /// An attempt sent HELLO at `helloSentAt` and waits for HELLO_ACK.
    case handshaking(helloSentAt: Int64)
    /// The Mac sleeps; the retry starts over when it wakes.
    case asleep
}
