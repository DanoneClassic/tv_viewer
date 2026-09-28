import CastDomain
import Foundation
import Testing
import TestSupport

private let feature = "session/sender_session"

@Suite struct SenderSessionTimeoutTests {
    @Test(arguments: try ExamplesTable.load(
        feature: feature,
        outline: "waiting for HELLO_ACK at exactly 5 s and one tick either side"
    ))
    func handshakeFailsOnlyAfterFiveSecondsWithoutHelloAck(row: ExampleRow) throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        harness.clock.set(ms: Int64(try row.int("elapsedMs")))
        harness.send(.tick)

        #expect(harness.label == (try row.string("state")))
    }

    @Test(arguments: try ExamplesTable.load(
        feature: feature,
        outline: "heartbeat timeout at exactly 3 s and one tick either side"
    ))
    func streamingFailsOnlyAfterThreeSilentSeconds(row: ExampleRow) throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        harness.clock.set(ms: Int64(try row.int("elapsedMs")))
        harness.send(.tick)

        #expect(harness.label == (try row.string("state")))
    }

    @Test func aHandshakeTimeoutClosesTheConnectionWithoutRetrying() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        harness.clock.set(ms: 5_001)
        let effects = harness.send(.tick)

        #expect(effects == [.closeConnection, .reportFailure(.timeout)])
    }

    @Test func aHeartbeatTimeoutWhileStreamingStopsMirroringAndCloses() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        harness.clock.set(ms: 3_001)
        let effects = harness.send(.tick)

        #expect(effects == [.stopMirroring, .closeConnection, .reportFailure(.timeout)])
    }

    @Test func aSilentReceiverAlsoFailsAReadySession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        harness.clock.set(ms: 3_001)
        let effects = harness.send(.tick)

        #expect(harness.label == "failed(timeout)")
        #expect(effects == [.closeConnection, .reportFailure(.timeout)])
    }

    /// docs/protocol.md §2.3: "no frame of any type" — every received frame restarts the 3 s window.
    @Test(arguments: [
        SenderEvent.frameReceived,
        .pingReceived(t: 42),
        .keyframeRequestReceived,
        .receiverReportReceived(ReceiverReport(received: 60, lost: 0, lateFrames: 0, jitterMs: 2, decodeMs: 5)),
    ])
    func anyFrameFromTheReceiverRestartsTheHeartbeat(frame: SenderEvent) throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")
        harness.clock.set(ms: 2_000)
        harness.send(frame)

        harness.clock.set(ms: 5_000)
        harness.send(.tick)
        #expect(harness.label == "streaming")

        harness.clock.set(ms: 5_001)
        harness.send(.tick)
        #expect(harness.label == "failed(timeout)")
    }

    @Test func aFrameAlsoRestartsTheHeartbeatOfAReadySession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")
        harness.clock.set(ms: 2_000)
        harness.send(.frameReceived)

        harness.clock.set(ms: 5_000)
        harness.send(.tick)

        #expect(harness.label == "ready")
    }

    @Test func theHeartbeatStartsWhenPairingSucceeds() throws {
        var harness = SessionHarness()
        try harness.drive(to: "pairing")
        harness.clock.set(ms: 60_000)
        harness.send(.pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)))

        harness.clock.set(ms: 63_000)
        harness.send(.tick)

        #expect(harness.label == "ready")
    }

    /// docs/protocol.md §2.3: "The wait for the PIN is exempt from timeouts."
    @Test(arguments: ["awaitingPin", "pairing"])
    func theWaitForThePinIsExemptFromTimeouts(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        harness.clock.set(ms: 119_000)
        let effects = harness.send(.tick)

        #expect(harness.label == stateName)
        #expect(effects.isEmpty)
    }
}
