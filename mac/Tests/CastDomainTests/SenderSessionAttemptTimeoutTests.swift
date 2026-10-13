import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.6: an attempt whose connection never opens (a Bonjour name that no longer resolves sits in
/// "preparing" with no error) must not hold the retry forever. After 5 s it counts as failed.
@Suite struct SenderSessionAttemptTimeoutTests {
    /// specs/features/session/sender_reconnect.feature "an attempt still opening its connection".
    @Test(arguments: try ExamplesTable.load(feature: "session/sender_reconnect", outline: "an attempt still opening its connection"))
    func aHangingAttemptEndsAsTheFeatureSays(row: ExampleRow) throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        let named: [String: [SenderEffect]] = ["none": [], "the connection is closed": [.closeConnection]]

        let effects = harness.tick(at: 500 + Int64(try row.int("afterMs")))

        #expect(retryLabel(harness.session.state) == (try row.string("nextState")))
        #expect(effects == named[try row.string("effects")])
        let next: String
        if case .waiting(let due)? = harness.retryPhase { next = "due at \(due)" } else { next = "not scheduled" }
        #expect(next == (try row.string("next")))
    }

    @Test func anAttemptStillConnectingAtTheLimitKeepsWaiting() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)

        #expect(harness.tick(at: 5_500) == [])
        #expect(harness.retryPhase == .connecting)
    }

    @Test func anAttemptThatDoesNotConnectWithinFiveSecondsIsClosedAndTheNextOneWaits() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)

        #expect(harness.tick(at: 5_501) == [.closeConnection])
        #expect(harness.retryPhase == .waiting(untilMs: 6_501))
    }

    @Test func theNextAttemptGetsItsOwnFiveSeconds() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.tick(at: 5_501)
        harness.tick(at: 6_501)

        #expect(harness.tick(at: 11_501) == [])
        #expect(harness.tick(at: 11_502) == [.closeConnection])
    }

    @Test func aHangingAttemptAfterTheWindowEndsTheRetry() throws {
        var harness = try lostHarness()
        harness.tick(at: 500)
        harness.send(.connectionFailed)
        var due: Int64 = 0
        while case .waiting(let next)? = harness.retryPhase {
            due = next
            harness.tick(at: next)
            if harness.retryPhase == .connecting, next > 110_000 { break }
            harness.send(.connectionFailed)
        }

        let effects = harness.tick(at: due + 5_001)

        #expect(harness.label == "failed(connection)")
        #expect(effects == [.closeConnection, .reportFailure(.connection)])
    }
}
