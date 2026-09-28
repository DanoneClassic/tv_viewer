import CastDomain
import Foundation
import Testing
import TestSupport

private let protocolErrorEnd: [SenderEffect] = [.sendBye(.protocolError), .closeConnection, .reportFailure(.protocolError)]

/// docs/protocol.md §2.1: a malformed frame from the receiver ends the session with BYE protocol_error.
@Suite struct SenderSessionProtocolErrorTests {
    @Test(arguments: [
        ("handshaking", [SenderEffect]()),
        ("awaitingPin", [.hidePinPrompt]),
        ("pairing", [.hidePinPrompt]),
        ("ready", []),
        ("streaming", [.stopMirroring]),
    ])
    func aMalformedFrameEndsTheSessionWithByeProtocolError(stateName: String, teardown: [SenderEffect]) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.protocolErrorReceived)

        #expect(harness.label == "failed(protocol_error)")
        #expect(effects == teardown + protocolErrorEnd)
    }

    /// docs/protocol.md §2.2: unknown types are not forward-compatible before the handshake finishes.
    @Test(arguments: [
        ("handshaking", [SenderEffect]()),
        ("awaitingPin", [.hidePinPrompt]),
        ("pairing", [.hidePinPrompt]),
    ])
    func anUnknownMessageTypeDuringTheHandshakeIsAProtocolError(stateName: String, teardown: [SenderEffect]) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.unknownMessageReceived)

        #expect(harness.label == "failed(protocol_error)")
        #expect(effects == teardown + protocolErrorEnd)
    }

    /// docs/protocol.md §2.2: after the handshake unknown types are ignored, but they still prove the peer is alive.
    @Test(arguments: ["ready", "streaming"])
    func anUnknownMessageTypeAfterTheHandshakeIsIgnoredButKeepsTheLinkAlive(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)
        harness.clock.set(ms: 2_500)

        let effects = harness.send(.unknownMessageReceived)
        harness.clock.set(ms: 5_000)
        harness.send(.tick)

        #expect(effects == [])
        #expect(harness.label == stateName)
    }

    @Test func pairingRequiredWithoutANonceIsAProtocolError() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        let effects = harness.send(.helloAckReceived(Fixture.ack(.pairingRequired, nonce: nil)))

        #expect(harness.label == "failed(protocol_error)")
        #expect(effects == protocolErrorEnd)
    }

    @Test func aSuccessfulPairResultWithoutATokenIsAProtocolError() throws {
        var harness = SessionHarness()
        try harness.drive(to: "pairing")

        let effects = harness.send(.pairResultReceived(PairResult(ok: true, pairingToken: nil, attemptsLeft: 3)))

        #expect(harness.label == "failed(protocol_error)")
        #expect(effects == [.hidePinPrompt] + protocolErrorEnd)
    }

    @Test func aStoredTokenIsPresentedInHello() throws {
        var harness = SessionHarness(trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: "stored"]))
        try harness.drive(to: "connecting")

        let effects = harness.send(.connectionEstablished)

        let hello = HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook", pairingToken: "stored")
        #expect(effects == [.sendHello(hello)])
    }
}
