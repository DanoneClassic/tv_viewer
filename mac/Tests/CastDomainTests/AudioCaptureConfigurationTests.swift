import CastDomain
import Testing

/// What the audio capture is asked for follows the negotiated STREAM_START audio, so the sound the
/// TV expects (docs/protocol.md §2.2) is the sound that is captured.
@Suite struct AudioCaptureConfigurationTests {
    @Test(arguments: [(48_000, 2), (44_100, 1)])
    func capturesAtTheNegotiatedRateAndChannelCount(rate: Int, channels: Int) {
        let configuration = AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: rate, channels: channels))

        #expect(configuration.sampleRate == rate)
        #expect(configuration.channels == channels)
    }

    /// The Mac's own sounds (the app's) are not part of the mirrored audio.
    @Test func leavesOutTheAudioOfTheAppItself() {
        let configuration = AudioCaptureConfiguration(for: AudioConfig(codec: "pcm", sampleRate: 48_000, channels: 2))

        #expect(configuration.excludesCurrentProcessAudio)
    }
}
