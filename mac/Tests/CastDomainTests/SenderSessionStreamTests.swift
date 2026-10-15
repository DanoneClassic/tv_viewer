import CastDomain
import Foundation
import Testing
import TestSupport

private let report = ReceiverReport(received: 590, lost: 10, lateFrames: 1)
private let lowerVideo = StreamConfig(
    codec: "h264", resolution: Resolution(width: 1280, height: 720), fps: 60, bitrate: 6_000_000, maxBitrate: 12_000_000
)

@Suite struct SenderSessionStreamTests {
    /// STREAM_STARTED{mediaPort}: the receiver listens, so mirroring can start sending UDP there.
    @Test func streamStartedStartsMirroringToTheMediaPort() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.streamStartedReceived(mediaPort: 47_801))

        #expect(effects == [.startMirroring(Fixture.config, mediaPort: 47_801)])
        #expect(harness.label == "streaming")
    }

    /// STREAM_STOP from the receiver ends the stream but keeps the session.
    @Test func streamStopFromTheReceiverStopsMirroringAndKeepsTheSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.streamStopReceived)

        #expect(effects == [.stopMirroring])
        #expect(harness.label == "ready")
    }

    /// Changed settings stop the running stream and keep the session, so a new stream can be planned on the same link.
    @Test func aRestartRequestStopsMirroringAndTellsTheReceiverButKeepsTheSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.restartStreamRequested)

        #expect(effects == [.stopMirroring, .sendStreamStop])
        #expect(harness.label == "ready")
    }

    /// The plan's crop/stretch choice stays with the stream when its bitrate or size is reconfigured.
    @Test func aReconfiguredStreamKeepsItsScreenFit() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")
        let cropped = StreamStart(video: Fixture.config.video, audio: Fixture.config.audio, fit: .crop)
        _ = harness.send(.startRequested(cropped))

        _ = harness.send(.reconfigureRequested(lowerVideo))
        let started = harness.send(.streamStartedReceived(mediaPort: 47_801))

        let reconfigured = StreamStart(video: lowerVideo, audio: Fixture.config.audio, fit: .crop)
        #expect(started == [.startMirroring(reconfigured, mediaPort: 47_801)])
    }

    @Test func keyframeRequestForcesAnIdrWhileStreaming() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        #expect(harness.send(.keyframeRequestReceived) == [.forceKeyframe])
    }

    @Test func receiverReportFeedsTheBitrateControlWhileStreaming() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        #expect(harness.send(.receiverReportReceived(report)) == [.applyReceiverReport(report)])
    }

    @Test(arguments: [
        SenderEvent.keyframeRequestReceived,
        .receiverReportReceived(report),
        .reconfigureRequested(lowerVideo),
        .streamStopReceived,
        .restartStreamRequested,
    ])
    func streamOnlyEventsAreIgnoredWhenNotStreaming(event: SenderEvent) throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        #expect(harness.send(event) == [])
        #expect(harness.label == "ready")
    }

    /// STREAM_RECONFIGURE changes bitrate or resolution without restarting the stream.
    @Test func reconfigureSendsStreamReconfigureAndUpdatesTheStream() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.reconfigureRequested(lowerVideo))
        let started = harness.send(.streamStartedReceived(mediaPort: 47_801))

        let reconfigured = StreamStart(video: lowerVideo, audio: Fixture.config.audio)
        #expect(effects == [.sendStreamReconfigure(lowerVideo)])
        #expect(started == [.startMirroring(reconfigured, mediaPort: 47_801)])
    }

    /// The protocol has no "internal error" BYE reason; protocol_error is the closest one.
    @Test func aMirroringFailureEndsTheSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "streaming")

        let effects = harness.send(.mirroringFailed)

        #expect(harness.label == "failed(mirroring)")
        #expect(effects == [.stopMirroring, .sendBye(.protocolError), .closeConnection, .reportFailure(.mirroring)])
    }

    /// A stream that cannot even be planned (no common codec, no display to capture) fails a
    /// connected session before STREAM_START, so the user sees why nothing is mirrored.
    @Test func aMirroringFailureBeforeTheStreamEndsTheConnectedSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        let effects = harness.send(.mirroringFailed)

        #expect(harness.label == "failed(mirroring)")
        #expect(effects == [.sendBye(.protocolError), .closeConnection, .reportFailure(.mirroring)])
    }

    /// The pairing already succeeded on the TV; an unsaved token only means pairing again next time.
    @Test func aTrustStoreFailureDoesNotEndThePairedSession() throws {
        var harness = SessionHarness()
        try harness.drive(to: "ready")

        #expect(harness.send(.trustStoreFailed) == [])
        #expect(harness.label == "ready")
    }
}
