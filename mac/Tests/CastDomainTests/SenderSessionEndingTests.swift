import CastDomain
import Foundation
import Testing
import TestSupport

/// What each connected state started and must undo when the session ends.
private let teardownByState: [String: [SenderEffect]] = [
    "handshaking": [],
    "awaitingPin": [.hidePinPrompt],
    "pairing": [.hidePinPrompt],
    "ready": [],
    "streaming": [.stopMirroring],
]

private let connectedStates = ["handshaking", "awaitingPin", "pairing", "ready", "streaming"]

@Suite struct SenderSessionEndingTests {
    /// In `handshaking` a BYE user means the TV app is not open (ADR-007, SenderSessionTvAppClosedTests).
    @Test(arguments: connectedStates.filter { $0 != "handshaking" })
    func byeUserFromAnyConnectedStateUndoesItAndReturnsToIdle(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.byeReceived(.user))

        #expect(harness.label == "idle")
        #expect(effects == (teardownByState[stateName] ?? []) + [.closeConnection])
    }

    /// Any BYE reason but `user` is an error the user sees.
    @Test(arguments: [
        (ByeReason.protocolError, SessionFailure.protocolError),
        (.timeout, .timeout),
        (.versionMismatch, .versionMismatch),
        (.pairingFailed, .pairingFailed),
        (.busy, .busy),
    ])
    func byeWithAnErrorReasonFailsWithThatReason(reason: ByeReason, failure: SessionFailure) throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        let effects = harness.send(.byeReceived(reason))

        #expect(harness.session.state == .failed(failure))
        #expect(effects == [.closeConnection, .reportFailure(failure)])
    }

    /// docs/protocol.md §2.3: a receiver that already has a session answers the handshake with BYE busy.
    @Test func aBusyReceiverFailsTheHandshake() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        harness.send(.byeReceived(.busy))

        #expect(harness.label == "failed(busy)")
    }

    @Test(arguments: connectedStates)
    func stopFromAnyConnectedStateSaysByeAndReturnsToIdle(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.stopRequested)

        #expect(harness.label == "idle")
        #expect(effects == (teardownByState[stateName] ?? []) + [.sendBye(.user), .closeConnection])
    }

    @Test func stopWhileConnectingCancelsTheConnection() throws {
        var harness = SessionHarness()
        try harness.drive(to: "connecting")

        let effects = harness.send(.stopRequested)

        #expect(harness.label == "idle")
        #expect(effects == [.closeConnection])
    }

    @Test func stopAfterAFailureDismissesIt() throws {
        var harness = SessionHarness()
        try harness.drive(to: "connecting")
        harness.send(.connectionFailed)

        let effects = harness.send(.stopRequested)

        #expect(harness.label == "idle")
        #expect(effects == [])
    }

    @Test func aFailedSessionCanConnectAgain() throws {
        var harness = SessionHarness()
        try harness.drive(to: "connecting")
        harness.send(.connectionFailed)

        let effects = harness.send(.connectRequested(Fixture.tv))

        #expect(harness.label == "connecting")
        #expect(effects == [.openConnection(Fixture.tv.endpoint)])
    }

    /// The connection dropping without a BYE: nothing is left to close.
    @Test(arguments: connectedStates)
    func losingTheConnectionFailsTheSession(stateName: String) throws {
        var harness = SessionHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.disconnected)

        #expect(harness.label == "failed(connection)")
        #expect(effects == (teardownByState[stateName] ?? []) + [.reportFailure(.connection)])
    }
}
