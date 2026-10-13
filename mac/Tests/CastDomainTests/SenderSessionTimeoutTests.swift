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
    func streamingEndsOnlyAfterThreeSilentSeconds(row: ExampleRow) throws {
        var harness = try row.string("tv") == "paired" ? pairedHarness() : SessionHarness()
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
        .receiverReportReceived(ReceiverReport(received: 60, lost: 0, lateFrames: 0)),
        .streamStartedReceived(mediaPort: 47_801),
        .pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)),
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

    /// The 5 s HELLO_ACK window starts when HELLO is sent, not when the session was created.
    @Test func theHandshakeWindowStartsWhenHelloIsSent() throws {
        var harness = SessionHarness()
        try harness.drive(to: "connecting")
        harness.clock.set(ms: 10_000)
        harness.send(.connectionEstablished)

        harness.clock.set(ms: 15_000)
        harness.send(.tick)
        #expect(harness.label == "handshaking")

        harness.clock.set(ms: 15_001)
        harness.send(.tick)
        #expect(harness.label == "failed(timeout)")
    }

    /// A trusted receiver answers HELLO with ok: the heartbeat starts at that HELLO_ACK.
    @Test func theHeartbeatStartsWhenTheHandshakeSucceeds() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")
        harness.clock.set(ms: 4_000)
        harness.send(.helloAckReceived(Fixture.ack(.ok)))

        harness.clock.set(ms: 7_000)
        harness.send(.tick)
        #expect(harness.label == "ready")

        harness.clock.set(ms: 7_001)
        harness.send(.tick)
        #expect(harness.label == "failed(timeout)")
    }

    /// STREAM_STOP from the receiver is a frame too: the session it leaves in ready is alive from then on.
    @Test func streamStopFromTheReceiverRestartsTheHeartbeat() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")
        harness.clock.set(ms: 2_000)
        harness.send(.streamStopReceived)

        harness.clock.set(ms: 5_000)
        harness.send(.tick)
        #expect(harness.label == "ready")

        harness.clock.set(ms: 5_001)
        harness.send(.tick)
        #expect(harness.label == "failed(timeout)")
    }
}
