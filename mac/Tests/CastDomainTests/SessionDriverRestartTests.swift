import CastDomain
import Foundation
import Testing
import TestSupport

/// Settings apply while mirroring: the stream is stopped and planned again on the same link, from
/// the settings as they are now (no new connection, no PIN).
@Suite(.timeLimit(.minutes(1)))
struct SessionDriverRestartTests {
    private struct Rig {
        let connector = FakeControlConnector()
        let settings = StreamSettings(store: InMemoryPreferencesStore(
            StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil, matchTV: false)))
        let driver: SessionDriver
        var updates: AsyncStream<SessionUpdate>.AsyncIterator

        init() {
            let session = SenderSession(
                identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
            let autoStart = StreamAutoStart(
                settings: settings, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080)))
            driver = SessionDriver(
                session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: FakeMirroringFactory(), autoStart: autoStart)
            updates = driver.updates.makeAsyncIterator()
        }

        @discardableResult
        mutating func next(where predicate: (SessionUpdate) -> Bool) async -> SessionUpdate? {
            while let update = await updates.next() {
                if predicate(update) { return update }
            }
            return nil
        }

        mutating func stream() async {
            driver.submit(.connectRequested(Fixture.tv))
            await next { $0.event == .connectRequested(Fixture.tv) }
            for event in [SenderEvent.connectionEstablished, .helloAckReceived(Fixture.ack(.ok))] {
                connector.connections[0].push(event)
            }
            await next { $0.state.isStreamingState }
        }

        var frames: [SenderEffect] { connector.connections[0].sent }
    }

    @Test func aRestartStopsTheStreamAndStartsANewOneOnTheSameConnection() async {
        var rig = Rig()
        await rig.stream()

        rig.driver.submit(.restartStreamRequested)
        await rig.next { $0.event == .restartStreamRequested }
        await rig.next { $0.state.isStreamingState }

        #expect(rig.connector.connections.count == 1)
        #expect(rig.frames.filter { $0 == .sendStreamStop }.count == 1)
        #expect(rig.frames.filter { if case .sendStreamStart = $0 { true } else { false } }.count == 2)
    }

    @Test func theNewStreamIsPlannedFromTheSettingsOfThatMoment() async {
        var rig = Rig()
        await rig.stream()

        rig.settings.update {
            $0.profile = .quality
            $0.fillScreen = true
        }
        rig.driver.submit(.restartStreamRequested)
        await rig.next { $0.event == .restartStreamRequested }
        let update = await rig.next { $0.state.isStreamingState && $0.state.streamingStart?.fit == .crop }

        #expect(update?.state.streamingStart?.video.maxBitrate == StreamProfile.quality.maxBitrate)
    }

    @Test func aRestartWithNoStreamRunningDoesNothing() async {
        var rig = Rig()

        rig.driver.submit(.restartStreamRequested)
        rig.driver.submit(.connectRequested(Fixture.tv))
        let first = await rig.next { _ in true }

        #expect(first?.event == .restartStreamRequested)
        #expect(first?.state.isStreamingState == false)
        #expect(rig.connector.connections.isEmpty || rig.frames.isEmpty)
    }
}

private extension SenderState {
    var isStreamingState: Bool { streamingStart != nil }

    var streamingStart: StreamStart? {
        if case .streaming(_, let start) = self { return start }
        return nil
    }
}
