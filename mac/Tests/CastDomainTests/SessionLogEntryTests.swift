import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.6: one line per handled event, so a field test leaves a readable trail. It names the event,
/// the states and the effects, and never carries what they hold (tokens, PINs, proofs, addresses).
@Suite struct SessionLogEntryTests {
    private static let link = LiveLinkFixture.ready.link
    private static var retry: Reconnection {
        guard case .reconnecting(let retry) = LiveLinkFixture.lost.state else { fatalError("fixture is not reconnecting") }
        return retry
    }

    @Test func aTransitionNamesTheEventBothStatesAndTheEffects() {
        let entry = SessionLogEntry(
            event: .byeReceived(.user), from: .streaming(Self.link, Fixture.config), to: .idle,
            effects: [.stopMirroring, .closeConnection])

        #expect(entry.message == "byeReceived(user): streaming -> idle [stopMirroring, closeConnection]")
        #expect(!entry.isRoutine)
    }

    @Test(arguments: [
        (SenderState.failed(.timeout), "failed(timeout)"),
        (.idle, "idle"),
        (.connecting(Fixture.tv), "connecting"),
        (.handshaking(Fixture.tv, helloSentAt: 42), "handshaking"),
    ])
    func statesAreNamedWithoutTheirData(state: SenderState, name: String) {
        let entry = SessionLogEntry(event: .tick, from: state, to: state, effects: [])

        #expect(entry.message == "tick: \(name) -> \(name) []")
    }

    @Test func aRetryIsNamedWithItsPhase() {
        let entry = SessionLogEntry(event: .tick, from: .reconnecting(Self.retry), to: .idle, effects: [])

        #expect(entry.message == "tick: reconnecting(waiting) -> idle []")
    }

    @Test(arguments: [
        (SenderEffect.sendBye(.protocolError), "sendBye(protocolError)"),
        (.reportFailure(.connection), "reportFailure(connection)"),
        (.openConnection(Fixture.tv.endpoint), "openConnection"),
    ])
    func effectsAreNamedWithTheirReasonOnly(effect: SenderEffect, name: String) {
        let entry = SessionLogEntry(event: .tick, from: .idle, to: .idle, effects: [effect])

        #expect(entry.effects == [name])
    }

    @Test func secretsNeverReachTheLog() {
        let hello = HelloRequest(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook", pairingToken: "secret-token")
        let entries = [
            SessionLogEntry(event: .pinSubmitted("4821"), from: .idle, to: .idle, effects: [.sendPairConfirm(proof: "secret-proof")]),
            SessionLogEntry(event: .tick, from: .idle, to: .idle, effects: [.sendHello(hello)]),
            SessionLogEntry(
                event: .tick, from: .idle, to: .idle, effects: [.storeTrust(receiverId: "tv-1", pairingToken: "secret-token")]),
        ]

        for entry in entries {
            #expect(!entry.message.contains("4821"))
            #expect(!entry.message.contains("secret"))
            #expect(!entry.message.contains("192.168"))
        }
        #expect(entries[0].message == "pinSubmitted: idle -> idle [sendPairConfirm]")
    }

    @Test(arguments: [
        [SenderEffect.sendPing(t: 1)], [.sendPong(t: 2)], [.reportRoundTrip(milliseconds: 9)],
        [.applyReceiverReport(ReceiverReport(received: 1, lost: 0, lateFrames: 0))], [],
    ])
    func keepaliveWithoutAStateChangeIsRoutine(effects: [SenderEffect]) {
        let state = SenderState.streaming(Self.link, Fixture.config)

        #expect(SessionLogEntry(event: .tick, from: state, to: state, effects: effects).isRoutine)
    }

    @Test func anyOtherEffectOrAStateChangeIsNotRoutine() {
        let state = SenderState.streaming(Self.link, Fixture.config)

        #expect(!SessionLogEntry(event: .keyframeRequestReceived, from: state, to: state, effects: [.forceKeyframe]).isRoutine)
        #expect(!SessionLogEntry(event: .tick, from: state, to: .ready(Self.link), effects: []).isRoutine)
    }

    @Test func nothingHappenedIsQuiet() {
        #expect(SessionLogEntry(event: .tick, from: .idle, to: .idle, effects: []).isQuiet)
        #expect(!SessionLogEntry(event: .tick, from: .idle, to: .idle, effects: [.sendPing(t: 1)]).isQuiet)
    }
}

/// Live and lost states reached through a real session, since their links cannot be built directly.
enum LiveLinkFixture {
    case ready, lost

    var state: SenderState {
        var harness = pairedHarness()
        try? harness.drive(to: "ready")
        if self == .lost { harness.send(.disconnected) }
        return harness.session.state
    }

    var link: LiveLink {
        guard case .ready(let link) = state else { fatalError("fixture is not ready") }
        return link
    }
}
