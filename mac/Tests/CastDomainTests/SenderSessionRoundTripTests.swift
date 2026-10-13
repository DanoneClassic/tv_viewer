import CastDomain
import Foundation
import Testing
import TestSupport

/// docs/protocol.md §4.10: the Mac measures RTT from its own PING and the matching PONG.
@Suite struct SenderSessionRoundTripTests {
    /// Sends the keepalive PING at `pingAt`, then delivers its PONG `rtt` ms later.
    private func pingPong(_ harness: inout SessionHarness, pingAt: Int64, rtt: Int64) -> [SenderEffect] {
        harness.clock.set(ms: pingAt)
        harness.send(.tick)
        harness.clock.set(ms: pingAt + rtt)
        return harness.send(.pongReceived(t: pingAt))
    }

    @Test(arguments: ["ready", "streaming"])
    func reportsTheRoundTripOfAPong(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        #expect(pingPong(&harness, pingAt: 1_000, rtt: 24) == [.reportRoundTrip(milliseconds: 24)])
        #expect(harness.label == stateName)
    }

    @Test func smoothsTheReportedRoundTrip() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        _ = pingPong(&harness, pingAt: 1_000, rtt: 24)
        #expect(pingPong(&harness, pingAt: 2_000, rtt: 8) == [.reportRoundTrip(milliseconds: 22)])
    }

    @Test func aPongFromTheFutureReportsNothing() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")
        harness.clock.set(ms: 1_000)

        #expect(harness.send(.pongReceived(t: 1_001)) == [])
    }

    @Test(arguments: ["connecting", "handshaking", "awaitingPin", "pairing", "idle"])
    func reportsNothingBeforeTheLinkIsLive(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        #expect(harness.send(.pongReceived(t: 0)) == [])
        #expect(harness.label == stateName)
    }

    /// A PONG proves the receiver is alive, like any other frame (heartbeat, §2.3).
    @Test func aPongKeepsTheHeartbeatAlive() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")
        harness.clock.set(ms: 2_500)
        harness.send(.pongReceived(t: 2_000))
        harness.clock.set(ms: 5_000)

        #expect(harness.send(.tick).contains(.reportFailure(.timeout)) == false)
    }
}
