import CastDomain
import Foundation
import Testing
import TestSupport

/// A harness whose TV was paired before, so a lost session can be retried with its token.
func pairedHarness() -> SessionHarness {
    SessionHarness(trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: Fixture.token]))
}

/// The retry the session is in, or nil.
func reconnection(_ state: SenderState) -> Reconnection? {
    guard case .reconnecting(let reconnection) = state else { return nil }
    return reconnection
}

/// docs/architecture.md "Resilience (T7.3)": a live session that ends for a reason the user did
/// not cause is retried with the trusted token, without showing a failure.
@Suite struct SenderSessionReconnectTests {
    @Test(arguments: [
        ("streaming", SenderEvent.disconnected, [SenderEffect.stopMirroring]),
        ("ready", .disconnected, []),
        ("streaming", .byeReceived(.timeout), [.stopMirroring, .closeConnection]),
        ("ready", .byeReceived(.timeout), [.closeConnection]),
        ("streaming", .byeReceived(.protocolError), [.stopMirroring, .closeConnection]),
    ])
    func aLostLiveSessionUndoesItAndWaitsForTheFirstRetry(stateName: String, event: SenderEvent, effects: [SenderEffect]) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)
        harness.clock.set(ms: 2_000)

        #expect(harness.send(event) == effects)

        let retry = try #require(reconnection(harness.session.state))
        #expect(retry.tv == Fixture.tv)
        #expect(retry.wasStreaming == (stateName == "streaming"))
        #expect(retry.phase == .waiting(untilMs: 2_500))
    }

    @Test(arguments: ["ready", "streaming"])
    func aSilentTvIsRetriedAfterTheHeartbeatTimeout(stateName: String) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)
        harness.clock.set(ms: 3_001)

        let effects = harness.send(.tick)

        #expect(effects == (stateName == "streaming" ? [.stopMirroring] : []) + [.closeConnection])
        #expect(reconnection(harness.session.state)?.phase == .waiting(untilMs: 3_501))
    }

    @Test(arguments: [
        ("ready", SenderEvent.byeReceived(.busy), "failed(busy)"),
        ("ready", .byeReceived(.versionMismatch), "failed(version_mismatch)"),
        ("ready", .byeReceived(.pairingFailed), "failed(pairing_failed)"),
        ("streaming", .mirroringFailed, "failed(mirroring)"),
        ("streaming", .protocolErrorReceived, "failed(protocol_error)"),
        // A connection the user just asked for is not retried: its failure is shown.
        ("connecting", .connectionFailed, "failed(connection)"),
        ("handshaking", .disconnected, "failed(connection)"),
    ])
    func otherEndsAreShownAsBefore(stateName: String, event: SenderEvent, label: String) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)

        harness.send(event)

        #expect(harness.label == label)
    }

    /// ADR-007: BYE user means the person at the TV left the app; the Mac goes idle at once.
    @Test(arguments: ["ready", "streaming"])
    func aTvThatSaysByeUserIsNotRetried(stateName: String) throws {
        var harness = pairedHarness()
        try harness.drive(to: stateName)

        let effects = harness.send(.byeReceived(.user))

        #expect(harness.label == "idle")
        #expect(effects == (stateName == "streaming" ? [.stopMirroring] : []) + [.closeConnection])
    }

    @Test func aTvThatWasNeverPairedIsNotRetried() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.disconnected)

        #expect(harness.label == "failed(connection)")
        #expect(effects == [.stopMirroring, .reportFailure(.connection)])
    }
}
