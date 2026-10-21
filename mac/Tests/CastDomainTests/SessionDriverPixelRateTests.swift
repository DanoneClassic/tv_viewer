import CastDomain
import Foundation
import Testing
import TestSupport

private let mediaPort = 47_801
private let late = ReceiverReport(received: 100, lost: 0, lateFrames: 2)

private func video(_ width: Int, _ height: Int, fps: Int, bitrate: Int) -> StreamConfig {
    StreamConfig(codec: "h264", resolution: Resolution(width: width, height: height), fps: fps, bitrate: bitrate, maxBitrate: bitrate)
}

/// docs/protocol.md §5.1 "Pixel-rate adaptation" end to end: receiver reports of a TV that cannot
/// keep up restart the stream one rung lower on the same connection, and the TV keeps that rung.
@Suite(.timeLimit(.minutes(1)))
struct SessionDriverPixelRateTests {
    private struct Rig {
        let clock = FakeClock(startMs: 100_000)
        let connector = FakeControlConnector()
        let factory = FakeMirroringFactory()
        let settings: StreamSettings
        let driver: SessionDriver
        let planned: Bool
        var updates: AsyncStream<SessionUpdate>.AsyncIterator

        /// Without `planned` the driver has no planner and the test starts the stream itself.
        init(rungs: [String: Int] = [:], planned: Bool = true) {
            self.planned = planned
            var preferences = StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil, matchTV: false)
            preferences.pixelRateRungs = rungs
            settings = StreamSettings(store: InMemoryPreferencesStore(preferences))
            let session = SenderSession(
                identity: Fixture.identity, trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: clock)
            let autoStart = StreamAutoStart(settings: settings, display: FakeCaptureDisplay(Resolution(width: 1920, height: 1080)))
            driver = SessionDriver(
                session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: factory, autoStart: planned ? autoStart : nil)
            updates = driver.updates.makeAsyncIterator()
        }

        @discardableResult
        mutating func next(where predicate: (SessionUpdate) -> Bool) async -> SessionUpdate? {
            while let update = await updates.next() {
                if predicate(update) { return update }
            }
            return nil
        }

        mutating func receive(_ event: SenderEvent) async {
            connector.connections[0].push(event)
            await next { $0.event == event }
        }

        /// Connects; the planner starts the stream and the receiver answers STREAM_STARTED.
        mutating func stream() async -> StreamConfig? {
            driver.submit(.connectRequested(Fixture.tv))
            await next { $0.event == .connectRequested(Fixture.tv) }
            await receive(.connectionEstablished)
            await receive(.helloAckReceived(Fixture.ack(.ok)))
            if !planned { driver.submit(.startRequested(Fixture.config)) }
            return await started()
        }

        /// Waits for the next planned stream and lets the receiver accept it.
        mutating func started() async -> StreamConfig? {
            let update = await next { if case .startRequested = $0.event { true } else { false } }
            await receive(.streamStartedReceived(mediaPort: mediaPort))
            guard case .startRequested(let start) = update?.event else { return nil }
            return start.video
        }

        /// Late reports, each handled before the next one arrives.
        mutating func lateReports(_ count: Int = 3) async {
            for _ in 0..<count { await receive(.receiverReportReceived(late)) }
        }

        /// Late reports that must not step: a PING after them is handled after any step they asked
        /// for, so the frames sent by then show it. Only for that case: waiting for the PING would
        /// skip the `startRequested` of a restart.
        mutating func lateReportsWithoutStep() async {
            await lateReports()
            await receive(.pingReceived(t: 1))
        }

        var frames: [SenderEffect] { connector.connections[0].sent }
        var stops: Int { frames.filter { $0 == .sendStreamStop }.count }
    }

    @Test func anOverloadedTvGetsANewStreamOneRungLowerOnTheSameConnection() async {
        var rig = Rig()
        #expect(await rig.stream() == video(1920, 1080, fps: 60, bitrate: 12_000_000))

        await rig.lateReports()

        #expect(await rig.started() == video(1920, 1080, fps: 30, bitrate: 6_000_000))
        #expect(rig.connector.connections.count == 1)
        #expect(rig.stops == 1)
        #expect(rig.settings.preferences.pixelRateRungs == ["tv-1": 1])
    }

    @Test func theNextRungWaitsTenSecondsAfterTheLastStep() async {
        var rig = Rig()
        _ = await rig.stream()
        await rig.lateReports()
        _ = await rig.started()

        rig.clock.advance(byMs: 9_999)
        await rig.lateReportsWithoutStep()
        #expect(rig.stops == 1)

        rig.clock.advance(byMs: 1)
        await rig.lateReports(1)
        #expect(await rig.started() == video(1280, 720, fps: 30, bitrate: 2_666_666))
        #expect(rig.stops == 2)
        #expect(rig.settings.preferences.pixelRateRungs == ["tv-1": 2])
    }

    @Test func onTheLowestRungAnOverloadChangesNothing() async {
        var rig = Rig(rungs: ["tv-1": 2])
        #expect(await rig.stream() == video(1280, 720, fps: 30, bitrate: 2_666_666))

        await rig.lateReportsWithoutStep()

        #expect(rig.stops == 0)
        #expect(rig.factory.streams.count == 1)
        #expect(rig.settings.preferences.pixelRateRungs == ["tv-1": 2])
    }

    /// Only the planner knows the rungs; a driver without one keeps the stream it was given.
    @Test func withoutAPlannerAnOverloadChangesNothing() async {
        var rig = Rig(planned: false)
        #expect(await rig.stream() == Fixture.video)

        await rig.lateReportsWithoutStep()

        #expect(rig.stops == 0)
        #expect(rig.factory.streams.count == 1)
    }
}
