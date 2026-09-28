import CastDomain
import Foundation
import Testing
import TestSupport

private let attemptsOutline = "repeated wrong PIN attempts count down attemptsLeft, and the 3rd failure ends pairing"

private func attemptRows() throws -> [ExampleRow] {
    try ExamplesTable.load(feature: "session/sender_session", outline: attemptsOutline)
}

/// A receiver following docs/protocol.md §2.4 answers the n-th wrong proof with attemptsLeft 3 − n.
private func wrongAnswers(_ count: Int) -> [PairResult] {
    (1...count).map { Fixture.wrongPinResult(attemptsLeft: 3 - $0) }
}

@Suite struct PairingFlowTests {
    @Test func startsWithThreeAttemptsPerNonce() {
        #expect(PairingFlow(nonce: Fixture.nonce).attemptsLeft == 3)
    }

    @Test(arguments: try attemptRows())
    func wrongPinsCountDownAndTheThirdFailsPairing(row: ExampleRow) throws {
        var flow = PairingFlow(nonce: Fixture.nonce)

        let outcomes = wrongAnswers(try row.int("attempts")).map { flow.apply($0) }

        let expected: PairingOutcome = try row.string("state") == "awaitingPin"
            ? .retry(attemptsLeft: try row.int("attemptsLeft"))
            : .failed
        #expect(outcomes.last == expected)
        #expect(flow.attemptsLeft == (try row.int("attemptsLeft")))
    }

    @Test func theReceiversAttemptsLeftIsAuthoritative() {
        var flow = PairingFlow(nonce: Fixture.nonce)

        #expect(flow.apply(Fixture.wrongPinResult(attemptsLeft: 1)) == .retry(attemptsLeft: 1))
        #expect(flow.attemptsLeft == 1)
    }

    @Test func aSuccessfulResultCarriesTheIssuedToken() {
        var flow = PairingFlow(nonce: Fixture.nonce)

        let outcome = flow.apply(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3))

        #expect(outcome == .paired(pairingToken: Fixture.token))
    }

    @Test func aSuccessfulResultWithoutTokenIsMalformed() {
        var flow = PairingFlow(nonce: Fixture.nonce)

        #expect(flow.apply(PairResult(ok: true, pairingToken: nil, attemptsLeft: 3)) == .malformed)
    }

    @Test(arguments: ["0000", "4821", "9999"])
    func aFourDigitPinIsSignedWithTheNonceAndSenderId(pin: String) {
        let flow = PairingFlow(nonce: Fixture.nonce)
        let signer = FakePairingProofSigner()

        let proof = flow.proof(pin: pin, senderDeviceId: "mac-1", signer: signer)

        #expect(proof == signer.proof(pin: pin, nonce: Fixture.nonce, senderDeviceId: "mac-1"))
    }

    /// docs/protocol.md §2.4: the PIN has exactly 4 decimal (ASCII) digits.
    @Test(arguments: ["", "482", "48210", "48a1", " 482", "48.1", "\u{0664}\u{0668}\u{0662}\u{0661}"])
    func anythingButFourDigitsIsNotSigned(pin: String) {
        let flow = PairingFlow(nonce: Fixture.nonce)

        #expect(flow.proof(pin: pin, senderDeviceId: "mac-1", signer: FakePairingProofSigner()) == nil)
    }
}

@Suite struct SenderSessionPairingTests {
    @Test(arguments: try attemptRows())
    func wrongPinsKeepPromptingUntilTheThirdFailsTheSession(row: ExampleRow) throws {
        var harness = SessionHarness()
        try harness.drive(to: "awaitingPin")

        for answer in wrongAnswers(try row.int("attempts")) {
            harness.send(.pinSubmitted(Fixture.pin))
            harness.send(.pairResultReceived(answer))
        }

        #expect(harness.label == (try row.string("state")))
        if case .awaitingPin(let pending) = harness.session.state {
            #expect(pending.attemptsLeft == (try row.int("attemptsLeft")))
        }
    }

    @Test func aWrongPinShowsThePromptAgainWithTheAttemptsLeft() throws {
        var harness = SessionHarness()
        try harness.drive(to: "pairing")

        let effects = harness.send(.pairResultReceived(Fixture.wrongPinResult(attemptsLeft: 2)))

        #expect(effects == [.showPinPrompt(attemptsLeft: 2)])
    }

    @Test func theLastWrongPinHidesThePromptAndClosesTheConnection() throws {
        var harness = SessionHarness()
        try harness.drive(to: "pairing")

        let effects = harness.send(.pairResultReceived(Fixture.wrongPinResult(attemptsLeft: 0)))

        #expect(effects == [.hidePinPrompt, .closeConnection, .reportFailure(.pairingFailed)])
    }

    @Test func aMalformedPinIsRejectedWithoutAskingTheReceiver() throws {
        var harness = SessionHarness()
        try harness.drive(to: "awaitingPin")

        let effects = harness.send(.pinSubmitted("48a1"))

        #expect(effects == [.rejectMalformedPin])
        #expect(harness.label == "awaitingPin")
    }
}
