import CastDomain
import Foundation
import Testing
import TestSupport

private let retina = Resolution(width: 3024, height: 1964)

private func autoStart(_ display: Resolution? = retina, profile: StreamProfile = .lowLatency) -> StreamAutoStart {
    StreamAutoStart(profile: profile, display: FakeCaptureDisplay(display))
}

private let pcm = AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)

private func start(_ resolution: Resolution, bitrate: Int = 12_000_000, maxBitrate: Int? = nil, audio: AudioConfig? = pcm) -> SenderEvent {
    let video = StreamConfig(codec: "h264", resolution: resolution, fps: 60, bitrate: bitrate, maxBitrate: maxBitrate ?? bitrate)
    return .startRequested(StreamStart(video: video, audio: audio))
}

/// The state named `stateName` and the one the session reaches from it when `event` arrives.
private func step(from stateName: String, by event: SenderEvent) throws -> (SenderState, SenderState) {
    var harness = SessionHarness()
    try harness.drive(to: stateName)
    let previous = harness.session.state
    harness.send(event)
    return (previous, harness.session.state)
}

private let ackOk = SenderEvent.helloAckReceived(Fixture.ack(.ok))
private let paired = SenderEvent.pairResultReceived(PairResult(ok: true, pairingToken: Fixture.token, attemptsLeft: 3))

/// "Pick a TV → the screen is on the TV": once the handshake is done the stream starts by itself,
/// negotiated for that TV (docs/protocol.md §5.2–5.3). Audio is offered when the TV plays PCM.
@Suite struct StreamAutoStartTests {
    @Test(arguments: [("handshaking", ackOk), ("pairing", paired)])
    func aJustConnectedTvGetsAStreamNegotiatedForIt(stateName: String, event: SenderEvent) throws {
        let (previous, state) = try step(from: stateName, by: event)

        // The 1920×1080 TV caps the Retina display, which keeps its aspect ratio.
        #expect(autoStart().event(from: previous, to: state) == start(Resolution(width: 1920, height: 1080)))
    }

    @Test func aSmallerMacDisplayIsNeverUpscaledAndTheStreamKeepsTheTvShape() throws {
        let (previous, state) = try step(from: "handshaking", by: ackOk)
        let sut = autoStart(Resolution(width: 1280, height: 800), profile: .balanced)

        #expect(sut.event(from: previous, to: state) == start(Resolution(width: 1280, height: 720), bitrate: 12_000_000, maxBitrate: 20_000_000))
    }

    /// Only the step from the handshake into `ready` starts a stream: a TV that stopped the stream
    /// keeps the session without one, and a stray HELLO_ACK on a live link starts nothing.
    @Test(arguments: [
        ("ready", ackOk),
        ("streaming", SenderEvent.streamStopReceived),
        ("ready", SenderEvent.tick),
        ("ready", SenderEvent.startRequested(Fixture.config)),
        ("idle", SenderEvent.connectRequested(Fixture.tv)),
        ("awaitingPin", SenderEvent.pinSubmitted(Fixture.pin)),
    ])
    func otherStepsStartNothing(stateName: String, event: SenderEvent) throws {
        let (previous, state) = try step(from: stateName, by: event)

        #expect(autoStart().event(from: previous, to: state) == nil)
    }

    @Test func withoutADisplayToCaptureTheMirroringFails() throws {
        let (previous, state) = try step(from: "handshaking", by: ackOk)

        #expect(autoStart(nil).event(from: previous, to: state) == .mirroringFailed)
    }

    @Test func aTvWithoutH264CannotBeMirrored() throws {
        let receiver = ReceiverInfo(
            deviceId: "tv-1", deviceName: "Living Room TV", display: Fixture.receiver.display,
            videoCodecs: ["vp8"], audioCodecs: ["pcm"])
        let ack = SenderEvent.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil))
        let (previous, state) = try step(from: "handshaking", by: ack)

        #expect(autoStart().event(from: previous, to: state) == .mirroringFailed)
    }

    /// Sound is optional (STREAM_START `audio: null`): a TV that plays no PCM still gets the picture.
    @Test(arguments: [[], ["aac"], ["opus", "aac"]] as [[String]])
    func aTvThatPlaysNoPcmGetsTheScreenWithoutSound(audioCodecs: [String]) throws {
        let receiver = ReceiverInfo(
            deviceId: "tv-1", deviceName: "Living Room TV", display: Fixture.receiver.display,
            videoCodecs: ["h264"], audioCodecs: audioCodecs)
        let ack = SenderEvent.helloAckReceived(HelloAck(status: .ok, receiver: receiver, nonce: nil))
        let (previous, state) = try step(from: "handshaking", by: ack)

        #expect(autoStart().event(from: previous, to: state) == start(Resolution(width: 1920, height: 1080), audio: nil))
    }
}

/// docs/architecture.md "Resilience (T7.3)": a successful retry streams again only if the lost
/// session was streaming; a TV that had stopped the stream stays connected without one.
@Suite struct StreamAutoStartResumeTests {
    @Test(arguments: [("streaming", true), ("ready", false)])
    func aSuccessfulRetryResumesOnlyAStreamThatWasRunning(lostFrom: String, resumes: Bool) throws {
        var harness = try lostHarness(from: lostFrom)
        harness.tick(at: 500)
        harness.send(.connectionEstablished)
        let previous = harness.session.state
        harness.send(ackOk)

        let event = autoStart().event(from: previous, to: harness.session.state)

        #expect(event == (resumes ? start(Resolution(width: 1920, height: 1080)) : nil))
    }

    @Test func aRetryThatHasNotConnectedStartsNothing() throws {
        var harness = try lostHarness()
        let previous = harness.session.state
        harness.tick(at: 500)

        #expect(autoStart().event(from: previous, to: harness.session.state) == nil)
    }
}
