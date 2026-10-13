import CastDomain
import Foundation
import Testing
import TestSupport

/// ADR-007: a TV whose app is not on screen and may not bring itself forward answers the user's
/// HELLO with BYE user. The Mac says so calmly ("Open TV Cast on the TV") instead of going idle.
@Suite struct SenderSessionTvAppClosedTests {
    @Test(arguments: [false, true])
    func byeUserBeforeHelloAckAsksToOpenTheTvApp(paired: Bool) throws {
        var harness = paired ? pairedHarness() : SessionHarness()
        try harness.drive(to: "handshaking")

        let effects = harness.send(.byeReceived(.user))

        #expect(harness.session.state == .failed(.tvAppNotOpen))
        #expect(effects == [.closeConnection, .reportFailure(.tvAppNotOpen)])
    }

    @Test func otherByeReasonsBeforeHelloAckFailAsBefore() throws {
        var harness = SessionHarness()
        try harness.drive(to: "handshaking")

        harness.send(.byeReceived(.busy))

        #expect(harness.session.state == .failed(.busy))
    }

    @Test func aRetryAttemptAnsweredByeUserWaitsForTheNextAttempt() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionEstablished)

        #expect(harness.send(.byeReceived(.user)) == [.closeConnection])
        #expect(harness.retryPhase == .waiting(untilMs: 1_500))
    }
}
