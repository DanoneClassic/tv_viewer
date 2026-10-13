import CastDomain
import Foundation
import Testing
import TestSupport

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
        (.bye(.timeout), true),
        (.bye(.protocolError), true),
        (.bye(.busy), false),
        (.bye(.versionMismatch), false),
        (.bye(.pairingFailed), false),
        // ADR-007: the person at the TV chose to stop.
        (.bye(.user), false),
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

private let reconnectFeature = "session/sender_reconnect"

/// The schedule and the losses as specs/features/session/sender_reconnect.feature states them.
@Suite struct ReconnectPolicyFeatureTests {
    private let policy = ReconnectPolicy.standard

    @Test(arguments: try ExamplesTable.load(
        feature: reconnectFeature, outline: "when each attempt is due if every attempt fails at once"))
    func eachAttemptIsDueAsTheFeatureSays(row: ExampleRow) throws {
        var due: Int64? = 0
        for failed in 0..<(try row.int("attempt")) {
            guard let now = due else { break }
            due = policy.nextAttemptAt(failedAttempts: failed, now: now, lostAt: 0)
        }

        #expect(due.map(String.init) ?? "none" == (try row.string("dueMs")))
    }

    @Test(arguments: try ExamplesTable.load(
        feature: reconnectFeature, outline: "an attempt due exactly at the end of the window still runs"))
    func theWindowEndsAsTheFeatureSays(row: ExampleRow) throws {
        let due = policy.nextAttemptAt(failedAttempts: 9, now: Int64(try row.int("failedAtMs")), lostAt: 0)

        #expect(due.map { "due at \($0)" } ?? "none" == (try row.string("next")))
    }

    private static let losses: [String: LinkLoss] = [
        "heartbeat timeout": .heartbeatTimeout,
        "connection dropped": .connectionDropped,
        "network change": .networkChanged,
        "BYE with reason user": .bye(.user),
        "BYE with reason timeout": .bye(.timeout),
        "BYE with reason protocol_error": .bye(.protocolError),
        "BYE with reason busy": .bye(.busy),
        "BYE with reason version_mismatch": .bye(.versionMismatch),
        "BYE with reason pairing_failed": .bye(.pairingFailed),
        "mirroring failure": .mirroringFailed,
        "malformed frame": .malformedFrame,
    ]

    @Test(arguments: try ExamplesTable.load(feature: reconnectFeature, outline: "which ends of a live session start a retry"))
    func lossesAreRetriedAsTheFeatureSays(row: ExampleRow) throws {
        let loss = try #require(Self.losses[try row.string("loss")], "unknown loss in the feature")

        #expect(ReconnectPolicy.retries(after: loss) == (try row.string("retried") == "yes"))
    }
}
