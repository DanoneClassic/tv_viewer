import Testing
@testable import CastInfrastructure

/// ScreenCaptureKit audio is Float32 non-interleaved (one AudioBuffer per channel), but the layout
/// is the format description's to say, so an interleaved one is split into channels too.
@Suite struct PlanarAudioTests {
    @Test func separateBuffersAreTheChannels() {
        let channels = PlanarAudio.channels(from: [[1, 2, 3], [4, 5, 6]], interleaved: false, channelCount: 2)

        #expect(channels == [[1, 2, 3], [4, 5, 6]])
    }

    @Test func buffersBeyondTheChannelCountAreLeftOut() {
        let channels = PlanarAudio.channels(from: [[1], [2], [3]], interleaved: false, channelCount: 2)

        #expect(channels == [[1], [2]])
    }

    @Test func oneInterleavedBufferIsSplitFrameByFrame() {
        let channels = PlanarAudio.channels(from: [[1, 10, 2, 20, 3, 30]], interleaved: true, channelCount: 2)

        #expect(channels == [[1, 2, 3], [10, 20, 30]])
    }

    @Test func aTrailingPartialFrameOfAnInterleavedBufferIsDropped() {
        let channels = PlanarAudio.channels(from: [[1, 10, 2, 20, 3]], interleaved: true, channelCount: 2)

        #expect(channels == [[1, 2], [10, 20]])
    }

    @Test func noBuffersAreNoChannels() {
        #expect(PlanarAudio.channels(from: [], interleaved: true, channelCount: 2).isEmpty)
        #expect(PlanarAudio.channels(from: [], interleaved: false, channelCount: 2).isEmpty)
    }
}
