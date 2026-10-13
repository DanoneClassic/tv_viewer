import CastDomain
import Foundation
import Testing

/// docs/architecture.md "Resilience (T7.3)": retry after 0.5 s, then 1, 2, 4, 8 s, then every
/// 10 s, for at most 2 minutes in total.
@Suite struct ReconnectPolicyTests {
    private let policy = ReconnectPolicy.standard

    @Test(arguments: [
        (0, Int64(500)), (1, 1_000), (2, 2_000), (3, 4_000), (4, 8_000), (5, 10_000), (6, 10_000), (40, 10_000),
    ])
    func eachAttemptWaitsItsDelay(failedAttempts: Int, delayMs: Int64) {
        #expect(policy.nextAttemptAt(failedAttempts: failedAttempts, now: 7_000, lostAt: 0) == 7_000 + delayMs)
    }

    /// Every attempt fails the moment it starts: these are all the attempts the 2 minutes allow.
    @Test func attemptsThatFailAtOnceStopAfterTwoMinutes() {
        var times: [Int64] = []
        var now: Int64 = 1_000
        while let due = policy.nextAttemptAt(failedAttempts: times.count, now: now, lostAt: 1_000) {
            times.append(due - 1_000)
            now = due
        }
        let steady = stride(from: Int64(25_500), through: 115_500, by: 10_000)
        #expect(times == [500, 1_500, 3_500, 7_500, 15_500] + steady)
    }

    /// Exactly at the end of the window is still in time (like every other limit in this protocol).
    @Test(arguments: [(Int64(110_000), Int64?(120_000)), (110_001, nil)])
    func anAttemptDueAtTheEndOfTheWindowStillRuns(now: Int64, due: Int64?) {
        #expect(policy.nextAttemptAt(failedAttempts: 9, now: now, lostAt: 0) == due)
    }

    @Test func aCustomScheduleIsHonoured() {
        let short = ReconnectPolicy(delaysMs: [100], steadyDelayMs: 300, windowMs: 1_000)

        #expect(short.nextAttemptAt(failedAttempts: 0, now: 0, lostAt: 0) == 100)
        #expect(short.nextAttemptAt(failedAttempts: 1, now: 100, lostAt: 0) == 400)
        #expect(short.nextAttemptAt(failedAttempts: 2, now: 800, lostAt: 0) == nil)
    }
}

/// Which ends of a live session are retried, and which answers stop a running retry.
@Suite struct ReconnectReasonTests {
    @Test(arguments: [
        (LinkLoss.heartbeatTimeout, true),
        (.connectionDropped, true),
        (.networkChanged, true),
        (.bye(.user), true),
        (.bye(.timeout), true),
        (.bye(.protocolError), true),
        (.bye(.busy), false),
        (.bye(.versionMismatch), false),
        (.bye(.pairingFailed), false),
        // This Mac's own failures: trying the TV again would fail the same way.
        (.mirroringFailed, false),
        (.malformedFrame, false),
    ])
    func aLiveSessionIsRetriedOnlyForReasonsTheUserDidNotCause(loss: LinkLoss, retries: Bool) {
        #expect(ReconnectPolicy.retries(after: loss) == retries)
    }

    /// While a dropped session is still held by the TV (until its 3 s heartbeat ends), a retry is
    /// parked and then told `busy`: that attempt failed, the retry goes on. A version or pairing
    /// verdict will not change by trying again.
    @Test(arguments: [
        (ByeReason.busy, true), (.user, true), (.timeout, true), (.protocolError, true),
        (.versionMismatch, false), (.pairingFailed, false),
    ])
    func aByeDuringARetryStopsItOnlyForAVerdict(reason: ByeReason, keepsRetrying: Bool) {
        #expect(ReconnectPolicy.keepsRetrying(afterAttemptBye: reason) == keepsRetrying)
    }
}
