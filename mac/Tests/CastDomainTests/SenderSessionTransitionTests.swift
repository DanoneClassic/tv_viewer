import CastDomain
import Foundation
import Testing
import TestSupport

private let feature = "session/sender_session"

/// The spec's event wording, mapped to the event the control channel or the UI reports.
private let specEvents: [String: SenderEvent] = [
    "connect(tv) is requested": .connectRequested(Fixture.tv),
    "the TCP connection is established": .connectionEstablished,
    "HELLO_ACK with status ok is received": .helloAckReceived(Fixture.ack(.ok)),
    "start is requested": .startRequested(Fixture.config),
    "HELLO_ACK with status pairing_required is received":
        .helloAckReceived(Fixture.ack(.pairingRequired, nonce: Fixture.nonce)),
    "the user submits a PIN": .pinSubmitted(Fixture.pin),
    "PAIR_RESULT with ok true is received":
        .pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3)),
    "the TCP connection fails": .connectionFailed,
    "HELLO_ACK with status version_mismatch is received": .helloAckReceived(Fixture.ack(.versionMismatch)),
    "stop is requested by the user": .stopRequested,
    "BYE with reason user is received": .byeReceived(.user),
    "BYE with reason protocol_error is received": .byeReceived(.protocolError),
]

/// The spec's effect wording for each row ("event => effect"), as the exact effects the adapters run.
private let specEffects: [String: [SenderEffect]] = [
    "connect(tv) is requested => TCP connect is initiated": [.openConnection(Fixture.tv.endpoint)],
    "the TCP connection is established => HELLO is sent": [.sendHello(Fixture.hello)],
    "HELLO_ACK with status ok is received => no further action": [],
    "start is requested => STREAM_START is sent": [.sendStreamStart(Fixture.config)],
    "HELLO_ACK with status pairing_required is received => the PIN prompt is shown": [.showPinPrompt(attemptsLeft: 3)],
    "the user submits a PIN => PAIR_CONFIRM is sent": [.sendPairConfirm(proof: Fixture.proof)],
    "PAIR_RESULT with ok true is received => the pairing token is stored":
        [.hidePinPrompt, .storeTrust(receiverId: Fixture.receiver.deviceId, pairingToken: Fixture.token)],
    "the TCP connection fails => an error is shown": [.reportFailure(.connection)],
    "HELLO_ACK with status version_mismatch is received => BYE is sent, an error is shown":
        [.sendBye(.versionMismatch), .closeConnection, .reportFailure(.versionMismatch)],
    "stop is requested by the user => the control connection is closed":
        [.stopMirroring, .sendBye(.user), .closeConnection],
    "BYE with reason user is received => the control connection is closed": [.stopMirroring, .closeConnection],
    // ADR-007: the TV app is not open and could not come forward.
    "BYE with reason user is received => the connection is closed, an error is shown":
        [.closeConnection, .reportFailure(.tvAppNotOpen)],
    "BYE with reason protocol_error is received => the control connection is closed":
        [.stopMirroring, .closeConnection, .reportFailure(.protocolError)],
]

enum SpecMappingError: Error {
    case unmapped(String)
}

private func mapped<Value>(_ table: [String: Value], _ key: String) throws -> Value {
    guard let value = table[key] else { throw SpecMappingError.unmapped(key) }
    return value
}

@Suite struct SenderSessionTransitionTests {
    @Test(arguments: try ExamplesTable.load(feature: feature, outline: "connecting and handshaking transitions"))
    func eachEventMovesToOneNextStateWithOneEffect(row: ExampleRow) throws {
        var harness = SessionHarness()
        try harness.drive(to: try row.string("state"))
        let event = try row.string("event")

        let effects = harness.send(try mapped(specEvents, event))

        #expect(harness.label == (try row.string("nextState")))
        #expect(effects == (try mapped(specEffects, "\(event) => \(try row.string("effect"))")))
    }
}
