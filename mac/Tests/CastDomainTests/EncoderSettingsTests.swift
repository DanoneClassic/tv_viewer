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

    /// docs/protocol.md §3.2: a keyframe every 60 s. The periodic IDR is the largest frame and,
    /// on a LAN, pure cost: loss recovery uses KEYFRAME_REQUEST.
    @Test(arguments: [(60, 3_600), (30, 1_800)])
    func aKeyframeComesAtLeastEverySixtySeconds(fps: Int, frames: Int) {
        let settings = EncoderSettings(for: stream(fps: fps))

        #expect(settings.maxKeyframeIntervalSeconds == 60)
        #expect(settings.maxKeyframeIntervalFrames == frames)
    }

    @Test func startsAtTheNegotiatedBitrate() {
        let settings = EncoderSettings(for: stream(bitrate: 8_000_000))

        #expect(settings.rateControl == RateControl(bitrate: 8_000_000))
    }
}

@Suite
struct RateControlTests {
    /// Peaks may reach 1.5 × the average within any one second, so a scene cut does not starve;
    /// within any 100 ms they may reach 2 × the average, so an IDR is spread over several frame
    /// times instead of one burst a slow TV cannot reassemble within its 100 ms window.
    @Test(arguments: [
        (12_000_000, 2_250_000, 300_000), (2_000_000, 375_000, 50_000), (35_000_000, 6_562_500, 875_000),
    ])
    func capsTheDataRatePerSecondAndPer100Ms(bitrate: Int, bytesPerSecond: Int, bytesPer100Ms: Int) {
        let rate = RateControl(bitrate: bitrate)

        #expect(rate.averageBitrate == bitrate)
        #expect(rate.dataRateLimits == [
            DataRateLimit(bytes: bytesPerSecond, windowMs: 1_000),
            DataRateLimit(bytes: bytesPer100Ms, windowMs: 100),
        ])
    }

    @Test func aRateCanCarryItsOwnLimits() {
        let rate = RateControl(averageBitrate: 12_000_000, dataRateLimits: [DataRateLimit(bytes: 1, windowMs: 1_000)])

        #expect(rate.averageBitrate == 12_000_000)
        #expect(rate.dataRateLimits == [DataRateLimit(bytes: 1, windowMs: 1_000)])
    }
}
