import CastDomain
import Foundation
import Testing
import TestSupport

/// docs/architecture.md "Resilience (T7.3)": on sleep the Mac says BYE{user} and stops capture,
/// so the TV is idle at once; on wake it reconnects if it was streaming before sleep.
@Suite struct SenderSessionSleepTests {
    @Test func aStreamGoingToSleepSaysByeAndWaitsForTheWake() throws {
        var harness = pairedHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.systemWillSleep)

        #expect(effects == [.stopMirroring, .sendBye(.user), .closeConnection])
        #expect(harness.retryPhase == .asleep)
        #expect(reconnection(harness.session.state)?.wasStreaming == true)
    }

    @Test func aConnectionWithoutAStreamIsEndedBySleep() throws {
        var harness = pairedHarness()
        try harness.drive(to: "ready")

        #expect(harness.send(.systemWillSleep) == [.sendBye(.user), .closeConnection])
        #expect(harness.label == "idle")
    }

    @Test func aStreamToATvThatWasNeverPairedIsEndedBySleep() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        #expect(harness.send(.systemWillSleep) == [.stopMirroring, .sendBye(.user), .closeConnection])
        #expect(harness.label == "idle")
    }

    /// A connection still being set up ends the way Stop ends it.
    @Test(arguments: ["connecting", "handshaking", "awaitingPin", "pairing"])
    func aConnectionBeingSetUpEndsAsIfStopped(stateName: String) throws {
        var stopped = pairedHarness()
        try stopped.drive(to: stateName)
        var harness = pairedHarness()
        try harness.drive(to: stateName)

        #expect(harness.send(.systemWillSleep) == stopped.send(.stopRequested))
        #expect(harness.label == "idle")
    }

    @Test(arguments: [SenderEvent.systemWillSleep, .systemDidWake])
    func anIdleSessionIgnoresSleepAndWake(event: SenderEvent) {
        var harness = pairedHarness()

        #expect(harness.send(event) == [])
        #expect(harness.label == "idle")
    }

    @Test func noAttemptIsMadeWhileAsleep() throws {
        var harness = pairedHarness()
        try harness.drive(to: "streaming")
        harness.send(.systemWillSleep)

        #expect(harness.tick(at: 60_000) == [])
        #expect(harness.retryPhase == .asleep)
    }

    /// The 2 minutes start at the wake, however long the Mac slept.
    @Test func theWakeStartsAFreshRetry() throws {
        var harness = pairedHarness()
        try harness.drive(to: "streaming")
        harness.send(.systemWillSleep)
        harness.clock.set(ms: 3_600_000)

        #expect(harness.send(.systemDidWake) == [])
        #expect(harness.retryPhase == .waiting(untilMs: 3_600_500))
        var opened = 0
        while case .waiting(let due)? = harness.retryPhase {
            if !harness.tick(at: due).isEmpty { opened += 1 }
            harness.send(.connectionFailed)
        }
        #expect(opened == 15)
        #expect(harness.label == "idle")
    }

    @Test(arguments: ["ready", "streaming"])
    func aWakeWithoutSleepChangesNothing(stateName: String) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)

        #expect(harness.send(.systemDidWake) == [])
        #expect(harness.label == stateName)
    }

    /// A retry of a stream goes to sleep too, closing the attempt it has open.
    @Test(arguments: [
        ([SenderEvent](), [SenderEffect]()),
        ([.tick], [.closeConnection]),
        ([.tick, .connectionEstablished], [.sendBye(.user), .closeConnection]),
    ])
    func aRetryOfAStreamSleepsUntilTheWake(events: [SenderEvent], closing: [SenderEffect]) throws {
        var harness = try lostHarness()
        harness.clock.set(ms: 500)
        events.forEach { harness.send($0) }

        #expect(harness.send(.systemWillSleep) == closing)
        #expect(harness.retryPhase == .asleep)
    }

    @Test func aRetryOfAConnectionWithoutAStreamEndsWithSleep() throws {
        var harness = try lostHarness(from: "ready")

        #expect(harness.send(.systemWillSleep) == [])
        #expect(harness.label == "idle")
    }
}
