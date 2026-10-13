import CastDomain
import Foundation
import Testing
import TestSupport

private let wifi = NetworkPath(isSatisfied: true, interfaces: ["en0"])
private let ethernet = NetworkPath(isSatisfied: true, interfaces: ["en1"])

extension SessionHarness {
    /// The path the Mac starts on, then another one at `ms`; it settles 1 s later.
    mutating func switchNetwork(at ms: Int64) {
        send(.networkPathUpdated(wifi))
        clock.set(ms: ms)
        send(.networkPathUpdated(ethernet))
    }
}

/// docs/architecture.md "Resilience (T7.3)": when the active path changes, the session is dropped
/// at once (no waiting for the heartbeat), retried, and discovery starts over.
@Suite struct SenderSessionNetworkChangeTests {
    @Test func aStreamIsDroppedAtOnceAndRetried() throws {
        var harness = pairedHarness()
        try harness.drive(to: "streaming")
        harness.switchNetwork(at: 100)

        let effects = harness.tick(at: 1_100)

        #expect(effects == [.stopMirroring, .sendBye(.user), .closeConnection, .restartDiscovery])
        #expect(harness.retryPhase == .waiting(untilMs: 1_600))
    }

    @Test func aPathThatHasNotSettledChangesNothing() throws {
        var harness = pairedHarness()
        try harness.drive(to: "ready")
        harness.switchNetwork(at: 100)
        harness.tick(at: 900)

        #expect(harness.tick(at: 1_099) == [.sendPing(t: 1_099)])
        #expect(harness.label == "ready")
    }

    @Test func aStreamToATvThatWasNeverPairedEndsWithTheConnectionFailure() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")
        harness.switchNetwork(at: 100)

        let effects = harness.tick(at: 1_100)

        #expect(harness.label == "failed(connection)")
        #expect(effects == [.stopMirroring, .sendBye(.user), .closeConnection, .reportFailure(.connection), .restartDiscovery])
    }

    /// Discovery starts over in any state, so the list shows the TVs of the new network.
    @Test(arguments: ["idle", "awaitingPin"])
    func otherStatesOnlyRestartDiscovery(stateName: String) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)
        harness.switchNetwork(at: 100)

        #expect(harness.tick(at: 1_100) == [.restartDiscovery])
        #expect(harness.label == stateName)
    }

    /// A running retry tries the new network soon: its back-off starts over, its window does not.
    @Test(arguments: [
        ([SenderEvent](), [SenderEffect]()),
        ([.tick], [.closeConnection]),
        ([.tick, .connectionEstablished], [.sendBye(.user), .closeConnection]),
    ])
    func aRetryTriesTheNewNetworkHalfASecondLater(events: [SenderEvent], closing: [SenderEffect]) throws {
        var harness = try lostHarness()
        harness.clock.set(ms: 500)
        events.forEach { harness.send($0) }
        harness.switchNetwork(at: 600)

        #expect(harness.tick(at: 1_600) == closing + [.restartDiscovery])
        #expect(harness.retryPhase == .waiting(untilMs: 2_100))
    }

    @Test func aSleepingRetryWaitsForTheWake() throws {
        var harness = pairedHarness()
        try harness.drive(to: "streaming")
        harness.send(.systemWillSleep)
        harness.switchNetwork(at: 100)

        #expect(harness.tick(at: 1_100) == [.restartDiscovery])
        #expect(harness.retryPhase == .asleep)
    }

    @Test func aChangeTooLateInTheWindowEndsTheRetry() throws {
        var harness = try lostHarness()
        while case .waiting(let due)? = harness.retryPhase, due < 115_500 {
            harness.tick(at: due)
            harness.send(.connectionFailed)
        }
        harness.switchNetwork(at: 118_600)

        #expect(harness.tick(at: 119_600) == [.reportFailure(.connection), .restartDiscovery])
        #expect(harness.label == "failed(connection)")
    }
}
