import CastDomain
import Foundation
import Testing
import TestSupport

private let retina = Resolution(width: 3024, height: 1964)
private let pcm = AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2)

/// A session that has just finished its handshake: the step after which the stream is planned.
private func justConnected() throws -> (previous: SenderState, state: SenderState, link: LiveLink) {
    var harness = SessionHarness()
    try harness.drive(to: "handshaking")
    let previous = harness.session.state
    harness.send(.helloAckReceived(Fixture.ack(.ok)))
    guard case .ready(let link) = harness.session.state else { throw HarnessError.unknownState("ready") }
    return (previous, harness.session.state, link)
}

private func video(_ resolution: Resolution, bitrate: Int, maxBitrate: Int? = nil) -> StreamConfig {
    StreamConfig(codec: "h264", resolution: resolution, fps: 60, bitrate: bitrate, maxBitrate: maxBitrate ?? bitrate)
}

/// The settings menu decides what the next stream looks like (T6.1).
@Suite struct StreamAutoStartSettingsTests {
    private func sut(_ preferences: StreamPreferences = .standard, display: Resolution? = retina) -> (StreamAutoStart, StreamSettings) {
        let settings = StreamSettings(store: InMemoryPreferencesStore(preferences))
        return (StreamAutoStart(settings: settings, display: FakeCaptureDisplay(display)), settings)
    }

    @Test func soundOffMeansNoAudioEvenWhenTheTvPlaysPcm() throws {
        let (autoStart, _) = sut(StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil))
        let step = try justConnected()

        let event = autoStart.event(from: step.previous, to: step.state)

        #expect(event == .startRequested(StreamStart(video: video(Resolution(width: 1920, height: 1080), bitrate: 12_000_000), audio: nil)))
    }

    @Test func soundOnOffersPcmToATvThatPlaysIt() throws {
        let (autoStart, _) = sut()
        let step = try justConnected()

        let event = autoStart.event(from: step.previous, to: step.state)

        #expect(event == .startRequested(StreamStart(video: video(Resolution(width: 1920, height: 1080), bitrate: 12_000_000), audio: pcm)))
    }

    @Test func theChosenProfileSetsTheStreamParameters() throws {
        let (autoStart, _) = sut(StreamPreferences(profile: .balanced, audioEnabled: true, displayId: nil), display: Resolution(width: 1280, height: 800))
        let step = try justConnected()

        let event = autoStart.event(from: step.previous, to: step.state)

        #expect(event == .startRequested(StreamStart(video: video(Resolution(width: 1280, height: 720), bitrate: 12_000_000, maxBitrate: 20_000_000), audio: pcm)))
    }

    /// The menu may change the settings at any time; the stream that starts next uses the new ones.
    @Test func changedSettingsApplyToTheNextStream() throws {
        let (autoStart, settings) = sut()
        let step = try justConnected()

        settings.update { $0.audioEnabled = false }

        #expect(autoStart.event(from: step.previous, to: step.state) == .startRequested(
            StreamStart(video: video(Resolution(width: 1920, height: 1080), bitrate: 12_000_000), audio: nil)))
    }

    /// "Start mirroring" after the TV stopped the stream: planned like the first start.
    @Test func aConnectedLinkCanBeStartedOnDemand() throws {
        let (autoStart, _) = sut()
        let step = try justConnected()

        #expect(autoStart.event(for: step.link) == .startRequested(
            StreamStart(video: video(Resolution(width: 1920, height: 1080), bitrate: 12_000_000), audio: pcm)))
    }

    @Test func aStartOnDemandWithoutADisplayFailsTheMirroring() throws {
        let (autoStart, _) = sut(display: nil)

        #expect(autoStart.event(for: try justConnected().link) == .mirroringFailed)
    }
}
