import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.5/T8.6: App Nap throttles the timers of a menu bar app with no window, so the Mac keeps an
/// activity assertion while it is connected (PING and the heartbeat), streams, or retries a lost
/// stream: all of them need on-time ticks.
@Suite struct ActivityHoldTests {
    private static var streaming: SenderState { .streaming(LiveLinkFixture.ready.link, Fixture.config) }

    @Test(arguments: [
        ("streaming", true), ("reconnecting", true), ("ready", true), ("idle", false),
        ("connecting", false), ("failed", false),
    ])
    func whichStatesHoldTheAssertion(name: String, held: Bool) {
        let states: [String: SenderState] = [
            "streaming": Self.streaming, "reconnecting": LiveLinkFixture.lost.state, "ready": LiveLinkFixture.ready.state,
            "idle": .idle, "connecting": .connecting(Fixture.tv), "failed": .failed(.timeout),
        ]
        var hold = ActivityHold()

        let change = hold.update(for: states[name] ?? .idle)

        #expect(change == (held ? .begin : nil))
        #expect(hold.isHeld == held)
    }

    @Test func aRetryWhileTheMacSleepsDoesNotHoldIt() {
        var hold = ActivityHold()
        _ = hold.update(for: Self.streaming)

        var harness = pairedHarness()
        try? harness.drive(to: "streaming")
        harness.send(.systemWillSleep)

        #expect(harness.retryPhase == .asleep)
        #expect(hold.update(for: harness.session.state) == .end)
    }

    @Test func itBeginsOnceAndEndsOnceWhenTheStreamStops() {
        var hold = ActivityHold()

        let changes = [Self.streaming, Self.streaming, LiveLinkFixture.lost.state, .idle, .idle].map { hold.update(for: $0) }

        #expect(changes == [.begin, nil, nil, .end, nil])
    }

    @Test func theDriverBeginsTheAssertionWhenStreamingAndEndsItOnStop() async {
        let activity = FakeActivityAssertion()
        let session = SenderSession(
            identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
        let connector = FakeControlConnector()
        let driver = SessionDriver(session: session, connector: connector, trustSaver: FakeTrustSaver(), activity: activity)
        var updates = driver.updates.makeAsyncIterator()
        driver.submit(.connectRequested(Fixture.tv))
        _ = await updates.next()
        let connection = connector.connections[0]
        for event in [SenderEvent.connectionEstablished, .helloAckReceived(Fixture.ack(.ok))] {
            connection.push(event)
            _ = await updates.next()
        }

        driver.submit(.startRequested(Fixture.config))
        _ = await updates.next()
        #expect(activity.calls == ["begin"])

        driver.submit(.stopRequested)
        _ = await updates.next()
        #expect(activity.calls == ["begin", "end"])
    }
}
