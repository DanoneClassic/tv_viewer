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
        let clock = FakeClock()
        let driver: SessionDriver
        var updates: AsyncStream<SessionUpdate>.AsyncIterator

        init() throws {
            let modes = try displayModes(DisplayModeMatcherTests.macbook)
            display = FakeDisplayModes(modes: modes, current: modes[0])
            let matcher = DisplayModeMatcher(modes: display, displayId: { FakeDisplayModes.displayId })
            let settings = StreamSettings(store: InMemoryPreferencesStore())
            let session = SenderSession(
                identity: Fixture.identity, trustStore: InMemoryTrustStore(tokens: [Fixture.tv.id: Fixture.token]),
                proofSigner: FakePairingProofSigner(), clock: clock)
            driver = SessionDriver(
                session: session, connector: connector, trustSaver: FakeTrustSaver(),
                autoStart: StreamAutoStart(settings: settings, display: display, matcher: matcher), displayMatch: matcher)
            updates = driver.updates.makeAsyncIterator()
        }

        @discardableResult
        mutating func next(until predicate: (SessionUpdate) -> Bool) async -> SessionUpdate? {
            while let update = await updates.next() {
                if predicate(update) { return update }
            }
            return nil
        }

        /// Loses the stream and lets the first retry attempt open its connection.
        mutating func loseAndAttempt() async -> FakeControlConnection {
            connector.connections[0].push(.disconnected)
            await next { $0.event == .disconnected }
            clock.set(ms: 500)
            driver.submit(.tick)
            await next { $0.event == .tick }
            return connector.connections[connector.connections.count - 1]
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

    /// Changed settings restart the stream at once; the mode must not flip back and forth around it.
    @Test func aRestartForChangedSettingsKeepsTheSwitchedMode() async throws {
        var rig = try Rig()
        await rig.stream()

        rig.driver.submit(.restartStreamRequested)
        await rig.next { $0.event == .restartStreamRequested }
        await rig.next { $0.state.isStreamingState }

        #expect(rig.display.restores == 0)
        #expect(rig.display.switches.count == 1)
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

extension SessionDriverDisplayModeTests {
    /// Gate probe: reconnecting -> ready -> auto-start must not restore and switch again.
    @Test func aSuccessfulRetryKeepsTheSwitch() async throws {
        var rig = try Rig()
        await rig.stream()
        let attempt = await rig.loseAndAttempt()

        attempt.push(.connectionEstablished)
        attempt.push(.helloAckReceived(Fixture.ack(.ok)))
        await rig.next { $0.state.isStreamingState }

        #expect(rig.display.switches.count == 1)
        #expect(rig.display.restores == 0)
    }

    /// The link stays up (and keeps the activity assertion) but the stream is over.
    @Test func theTvStoppingTheStreamRestoresTheMode() async throws {
        var rig = try Rig()
        await rig.stream()

        rig.connector.connections[0].push(.streamStopReceived)
        await rig.next { $0.event == .streamStopReceived }

        #expect(rig.display.restores == 1)
    }

    @Test func aRetryThatGivesUpRestoresOnce() async throws {
        var rig = try Rig()
        await rig.stream()
        var attempt = await rig.loseAndAttempt()

        while true {
            attempt.push(.connectionFailed)
            let failed = await rig.next { $0.event == .connectionFailed }
            guard case .reconnecting(let retry)? = failed?.state, case .waiting(let due) = retry.phase else { break }
            rig.clock.set(ms: due)
            rig.driver.submit(.tick)
            await rig.next { $0.event == .tick }
            attempt = rig.connector.connections[rig.connector.connections.count - 1]
        }

        #expect(rig.display.restores == 1)
        #expect(rig.display.switches.count == 1)
    }
}

private extension SenderState {
    var isStreamingState: Bool {
        if case .streaming = self { return true }
        return false
    }
}
