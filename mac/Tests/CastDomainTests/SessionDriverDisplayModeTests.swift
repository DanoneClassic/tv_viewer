import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.7: the driver restores the display mode once the stream is over, and keeps it while a lost
/// stream is retried.
@Suite struct SessionDriverDisplayModeTests {
    private struct Rig {
        let display: FakeDisplayModes
        let connector = FakeControlConnector()
        let driver: SessionDriver
        var updates: AsyncStream<SessionUpdate>.AsyncIterator

        init() throws {
            let modes = try displayModes(DisplayModeMatcherTests.macbook)
            display = FakeDisplayModes(modes: modes, current: modes[0])
            let matcher = DisplayModeMatcher(modes: display, displayId: { FakeDisplayModes.displayId })
            let settings = StreamSettings(store: InMemoryPreferencesStore())
            let session = SenderSession(
                identity: Fixture.identity, trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: Fixture.token]),
                proofSigner: FakePairingProofSigner(), clock: FakeClock())
            driver = SessionDriver(
                session: session, connector: connector, trustSaver: FakeTrustSaver(),
                autoStart: StreamAutoStart(settings: settings, display: display, matcher: matcher), displayMatch: matcher)
            updates = driver.updates.makeAsyncIterator()
        }

        mutating func next(until predicate: (SessionUpdate) -> Bool) async {
            while let update = await updates.next() {
                if predicate(update) { return }
            }
        }

        mutating func stream() async {
            driver.submit(.connectRequested(Fixture.tv))
            await next { $0.event == .connectRequested(Fixture.tv) }
            for event in [SenderEvent.connectionEstablished, .helloAckReceived(Fixture.ack(.ok))] {
                connector.connections[0].push(event)
            }
            await next { $0.state.isStreamingState }
        }
    }

    @Test func stoppingTheStreamRestoresTheMode() async throws {
        var rig = try Rig()
        await rig.stream()
        #expect(rig.display.switches.count == 1)

        rig.driver.submit(.stopRequested)
        await rig.next { $0.event == .stopRequested }

        #expect(rig.display.restores == 1)
    }

    @Test func aRetryKeepsTheSwitchedMode() async throws {
        var rig = try Rig()
        await rig.stream()

        rig.connector.connections[0].push(.disconnected)
        await rig.next { $0.event == .disconnected }

        #expect(rig.display.restores == 0)
        #expect(rig.display.switches.count == 1)
    }

    @Test func sleepRestoresTheMode() async throws {
        var rig = try Rig()
        await rig.stream()

        rig.driver.submit(.systemWillSleep)
        await rig.next { $0.event == .systemWillSleep }

        #expect(rig.display.restores == 1)
    }
}

private extension SenderState {
    var isStreamingState: Bool {
        if case .streaming = self { return true }
        return false
    }
}
