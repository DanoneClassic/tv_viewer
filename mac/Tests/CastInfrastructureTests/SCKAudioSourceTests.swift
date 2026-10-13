import CastDomain
import CoreGraphics
import Testing
@testable import CastInfrastructure

/// Real ScreenCaptureKit audio capture. Like the screen capture it needs the Screen Recording
/// permission for the test runner, so it only runs where it is granted. That audio arrives is
/// checked by hand (play a sound), since a silent Mac may deliver nothing.
@Suite(
    .enabled(if: CGPreflightScreenCaptureAccess(), "needs the Screen Recording permission"),
    .timeLimit(.minutes(1))
)
struct SCKAudioSourceTests {
    private static let pcm = AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))

    @Test func startsAndStopsWithoutFailing() async throws {
        let source = SCKAudioSource()

        try await source.start(Self.pcm, into: AudioSink())
        await source.stop()
    }

    @Test func stoppingTwiceIsHarmless() async throws {
        let source = SCKAudioSource()

        try await source.start(Self.pcm, into: AudioSink())
        await source.stop()
        await source.stop()
    }

    @Test func stoppingWithoutStartingIsHarmless() async {
        await SCKAudioSource().stop()
    }
}
