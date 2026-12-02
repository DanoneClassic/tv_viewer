import CastDomain
import Foundation
import Testing
import TestSupport

private let mediaPort = 47801

private let serviceTv = TVDevice(
    id: "tv-1", name: "Living Room TV", model: nil, endpoint: .service(name: "Living Room TV"),
    maxResolution: nil, videoCodecs: ["h264"], source: .discovered)

/// A driver whose session reaches `streaming`, with a fake mirroring factory.
private struct MirroringRig {
    let connector: FakeControlConnector
    let factory: FakeMirroringFactory?
    let driver: SessionDriver
    var updates: AsyncStream<SessionUpdate>.AsyncIterator

    init(
        factory: FakeMirroringFactory? = FakeMirroringFactory(), autoStart: StreamAutoStart? = nil,
        resolvedPeer: PeerAddress? = nil
    ) {
        self.factory = factory
        connector = FakeControlConnector(resolvedPeer: resolvedPeer)
        let session = SenderSession(
            identity: Fixture.identity,
            trustStore: InMemoryTrustStore(),
            proofSigner: FakePairingProofSigner(),
            clock: FakeClock()
        )
        driver = SessionDriver(
            session: session, connector: connector, trustSaver: FakeTrustSaver(), mirroring: factory, autoStart: autoStart)
        updates = driver.updates.makeAsyncIterator()
    }

    @discardableResult
    mutating func next(where predicate: (SessionUpdate) -> Bool = { _ in true }) async -> SessionUpdate? {
        while let update = await updates.next() {
            if predicate(update) { return update }
        }
        return nil
    }

    @discardableResult
    mutating func submit(_ event: SenderEvent) async -> SessionUpdate? {
        driver.submit(event)
        return await next { $0.event == event }
    }

    @discardableResult
    mutating func receive(_ event: SenderEvent) async -> SessionUpdate? {
        connector.connections[0].push(event)
        return await next { $0.event == event }
    }

    /// Connects, starts the stream and lets the receiver answer STREAM_STARTED.
    mutating func startStreaming(to tv: TVDevice = Fixture.tv) async {
        await submit(.connectRequested(tv))
        await receive(.connectionEstablished)
        await receive(.helloAckReceived(Fixture.ack(.ok)))
        await submit(.startRequested(Fixture.config))
        await receive(.streamStartedReceived(mediaPort: mediaPort))
    }

    var stream: FakeMirroringStream? { factory?.streams.first }
}

@Suite(.timeLimit(.minutes(1)))
struct SessionDriverMirroringTests {
    /// "Pick a TV → the screen is on the TV": nobody has to ask for the stream after connecting.
    @Test func aConnectedTvIsSentStreamStartWithoutAskingTheUser() async {
        let display = FakeCaptureDisplay(Resolution(width: 1920, height: 1080))
        var rig = MirroringRig(autoStart: StreamAutoStart(profile: .lowLatency, display: display))
        let expected = Fixture.config // the fixture TV plays PCM, so the stream carries sound

        await rig.submit(.connectRequested(Fixture.tv))
        await rig.receive(.connectionEstablished)
        await rig.receive(.helloAckReceived(Fixture.ack(.ok)))
        let update = await rig.next { $0.event == .startRequested(expected) }

        #expect(update?.effects == [.sendStreamStart(expected)])
        #expect(rig.connector.connections[0].sent.last == .sendStreamStart(expected))
    }

    @Test func streamStartedRunsAStreamToTheReceiversMediaPort() async {
        var rig = MirroringRig()

        await rig.startStreaming()

        #expect(rig.factory?.requests == [
            FakeMirroringFactory.Request(start: Fixture.config, host: PeerAddress(host: "192.168.1.20"), mediaPort: mediaPort),
        ])
        #expect(await rig.stream?.nextAction() == .started)
    }

    /// A Bonjour TV is known by name only; the media goes to the address its control connection resolved.
    @Test func aDiscoveredTvGetsItsMediaAtTheResolvedPeer() async {
        let peer = PeerAddress(host: "fe80::1%en0")
        var rig = MirroringRig(resolvedPeer: peer)

        await rig.startStreaming(to: serviceTv)

        #expect(rig.factory?.requests == [FakeMirroringFactory.Request(start: Fixture.config, host: peer, mediaPort: mediaPort)])
    }

    @Test func aResolvedPeerWinsOverTheManualHost() async {
        let peer = PeerAddress(host: "10.0.0.7")
        var rig = MirroringRig(resolvedPeer: peer)

        await rig.startStreaming()

        #expect(rig.factory?.requests.first?.host == peer)
    }

    @Test func aDiscoveredTvWithoutAResolvedPeerFailsTheSessionWithoutBuildingAStream() async {
        var rig = MirroringRig()
        await rig.startStreaming(to: serviceTv)

        let update = await rig.next { $0.event == .mirroringFailed }

        #expect(update?.state == .failed(.mirroring))
        #expect(rig.factory?.requests == [])
    }

    @Test func stoppingTheSessionCancelsTheRunningStream() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()

        await rig.submit(.stopRequested)

        #expect(await rig.stream?.nextAction() == .cancelled)
    }

    @Test func streamStopFromTheReceiverCancelsTheRunningStream() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()

        await rig.receive(.streamStopReceived)

        #expect(await rig.stream?.nextAction() == .cancelled)
    }

    @Test func aKeyframeRequestReachesTheStream() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()

        await rig.receive(.keyframeRequestReceived)

        #expect(await rig.stream?.nextAction() == .keyframeForced)
    }

    /// docs/protocol.md §5.1: STREAM_RECONFIGURE plus an encoder update, without a restart.
    @Test func aReconfigureChangesTheRunningStreamsBitrate() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()
        let lower = StreamConfig(
            codec: "h264", resolution: Fixture.video.resolution, fps: 60, bitrate: 9_600_000, maxBitrate: 12_000_000)

        await rig.submit(.reconfigureRequested(lower))

        #expect(await rig.stream?.nextAction() == .bitrateSet(9_600_000))
        #expect(rig.connector.connections[0].sent.last == .sendStreamReconfigure(lower))
        #expect(rig.factory?.streams.count == 1)
    }

    /// docs/protocol.md §5.1: a report that changes the bitrate becomes STREAM_RECONFIGURE plus an
    /// encoder update on the running stream; a report that changes nothing sends nothing.
    @Test func aLossyReceiverReportLowersTheRunningStreamsBitrate() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()
        let lowered = StreamConfig(
            codec: "h264", resolution: Fixture.video.resolution, fps: 60, bitrate: 9_600_000, maxBitrate: 12_000_000)

        await rig.receive(.receiverReportReceived(ReceiverReport(received: 100, lost: 0, lateFrames: 0)))
        await rig.receive(.receiverReportReceived(ReceiverReport(received: 90, lost: 10, lateFrames: 0)))
        await rig.next { $0.event == .reconfigureRequested(lowered) }

        #expect(await rig.stream?.nextAction() == .bitrateSet(9_600_000))
        #expect(rig.connector.connections[0].sent.filter(\.isReconfigure) == [.sendStreamReconfigure(lowered)])
        #expect(rig.factory?.streams.count == 1)
    }

    @Test func aFailingStreamFailsTheSession() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()

        rig.stream?.fail(FakeMirroringError("encoder"))
        let update = await rig.next { $0.event == .mirroringFailed }

        #expect(update?.state == .failed(.mirroring))
    }

    /// The sound died, the picture goes on: the UI is told, and the session stays in `streaming`.
    @Test func aLostAudioPathIsReportedWhileTheStreamKeepsRunning() async {
        var rig = MirroringRig()
        await rig.startStreaming()
        _ = await rig.stream?.nextAction()

        rig.stream?.announce(.audioFailed)
        let update = await rig.next { $0.event == .audioFailed }

        #expect(update?.effects == [.reportAudioFailure])
        guard case .streaming = update?.state else {
            Issue.record("the session left streaming: \(String(describing: update?.state))")
            return
        }
    }

    /// A driver without a factory (as in the session-only tests) keeps streaming the control side.
    @Test func withoutAFactoryTheStreamEffectsAreIgnored() async {
        var rig = MirroringRig(factory: nil)
        await rig.startStreaming()

        let update = await rig.receive(.keyframeRequestReceived)

        guard case .streaming(_, let config) = update?.state else {
            Issue.record("the session left streaming: \(String(describing: update?.state))")
            return
        }
        #expect(config == Fixture.config)
    }

    @Test func aStreamThatCannotBeBuiltFailsTheSession() async {
        var rig = MirroringRig(factory: FakeMirroringFactory(failingWith: FakeMirroringError("no encoder")))
        await rig.startStreaming()

        let update = await rig.next { $0.event == .mirroringFailed }

        #expect(update?.state == .failed(.mirroring))
    }
}

private extension SenderEffect {
    var isReconfigure: Bool {
        if case .sendStreamReconfigure = self { return true }
        return false
    }
}
