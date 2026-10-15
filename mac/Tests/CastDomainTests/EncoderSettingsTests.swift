import Testing
import CastDomain

private func stream(width: Int = 1920, height: Int = 1080, fps: Int = 60, bitrate: Int = 12_000_000) -> StreamConfig {
    StreamConfig(
        codec: "h264", resolution: Resolution(width: width, height: height), fps: fps,
        bitrate: bitrate, maxBitrate: 35_000_000)
}

@Suite
struct EncoderSettingsTests {
    @Test(arguments: [(1920, 1080, 60), (3840, 2160, 30)])
    func encodesAtTheNegotiatedSizeAndFrameRate(width: Int, height: Int, fps: Int) {
        let settings = EncoderSettings(for: stream(width: width, height: height, fps: fps))

        #expect(settings.size == Resolution(width: width, height: height))
        #expect(settings.expectedFrameRate == fps)
    }

    /// docs/protocol.md §3.2: real time, no B-frames (no reordering).
    @Test func encodesInRealTimeWithoutReordering() {
        let settings = EncoderSettings(for: stream())

        #expect(settings.realTime)
        #expect(settings.allowsFrameReordering == false)
        #expect(settings.lowLatencyRateControl)
    }

    /// Low-latency rate control only takes the constrained profiles; High without B-frames is
    /// what every Android TV decoder plays.
    @Test func usesTheConstrainedHighProfile() {
        #expect(EncoderSettings(for: stream()).profile == .constrainedHigh)
    }

    /// docs/protocol.md §3.2 (T8.5): a keyframe every 10 s; the periodic IDR is the largest frame.
    @Test(arguments: [(60, 600), (30, 300)])
    func aKeyframeComesAtLeastEveryTenSeconds(fps: Int, frames: Int) {
        let settings = EncoderSettings(for: stream(fps: fps))

        #expect(settings.maxKeyframeIntervalSeconds == 10)
        #expect(settings.maxKeyframeIntervalFrames == frames)
    }

    @Test func startsAtTheNegotiatedBitrate() {
        let settings = EncoderSettings(for: stream(bitrate: 8_000_000))

        #expect(settings.rateControl == RateControl(bitrate: 8_000_000))
    }
}

@Suite
struct RateControlTests {
    /// Peaks may reach 1.5 × the average within any one second, so a scene cut does not starve.
    @Test(arguments: [(12_000_000, 2_250_000), (2_000_000, 375_000), (35_000_000, 6_562_500)])
    func capsTheDataRateAtOneAndAHalfTimesTheAveragePerSecond(bitrate: Int, bytesPerSecond: Int) {
        let rate = RateControl(bitrate: bitrate)

        #expect(rate.averageBitrate == bitrate)
        #expect(rate.dataRateLimitBytes == bytesPerSecond)
        #expect(rate.dataRateLimitSeconds == 1)
    }
}
