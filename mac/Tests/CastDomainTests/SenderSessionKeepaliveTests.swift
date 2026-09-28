import CastDomain
import Foundation
import Testing
import TestSupport

/// docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s; a PING is answered with PONG{t}.
@Suite struct SenderSessionKeepaliveTests {
    private func tick(_ harness: inout SessionHarness, at ms: Int64) -> [SenderEffect] {
        harness.clock.set(ms: ms)
        return harness.send(.tick)
    }

    @Test(arguments: ["ready", "streaming"])
    func pingsOnceASecondWithTheSenderClock(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        #expect(tick(&harness, at: 999) == [])
        #expect(tick(&harness, at: 1_000) == [.sendPing(t: 1_000)])
        #expect(tick(&harness, at: 1_999) == [])
        #expect(tick(&harness, at: 2_000) == [.sendPing(t: 2_000)])
        #expect(harness.label == stateName)
    }

    @Test func thePingScheduleStartsWhenPairingSucceeds() throws {
        var harness = SessionHarness()
        try harness.drive(to: "pairing")
        harness.clock.set(ms: 60_000)
        harness.send(.pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)))

        #expect(tick(&harness, at: 60_999) == [])
        #expect(tick(&harness, at: 61_000) == [.sendPing(t: 61_000)])
    }

    @Test func theHandshakeSendsNoPing() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        #expect(tick(&harness, at: 1_000) == [])
    }

    @Test(arguments: ["ready", "streaming"])
    func answersPingWithPongEchoingT(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        #expect(harness.send(.pingReceived(t: 123_456)) == [.sendPong(t: 123_456)])
        #expect(harness.label == stateName)
    }
}
