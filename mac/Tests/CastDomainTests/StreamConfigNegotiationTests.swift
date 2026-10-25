import Testing
import CastDomain

@Suite
struct StreamConfigNegotiationTests {
    private let mac = Resolution(width: 3024, height: 1964)
    private let tv = Resolution(width: 3840, height: 2160)

    @Test(arguments: [
        (StreamProfile.lowLatency, 60, 12_000_000, 1920),
        (StreamProfile.balanced, 60, 20_000_000, 1920),
        (StreamProfile.quality, 30, 50_000_000, 3024),
    ])
    func profileDeterminesFpsAndBitrateCeiling(profile: StreamProfile, fps: Int, maxBitrate: Int, width: Int) throws {
        let config = try StreamConfigNegotiator.negotiate(
            tvDisplay: tv, tvVideoCodecs: ["h264"], macDisplay: mac, profile: profile)

        #expect(config.fps == fps)
        #expect(config.maxBitrate == maxBitrate)
        #expect(config.bitrate == min(maxBitrate, 12_000_000))
        #expect(config.resolution.width == width)
        #expect(config.codec == "h264")
    }

    @Test(arguments: [
        (Resolution(width: 1000, height: 2000), Resolution(width: 1000, height: 562)),
        (Resolution(width: 4000, height: 800), Resolution(width: 1422, height: 800)),
        (Resolution(width: 1920, height: 1080), Resolution(width: 1920, height: 1080)),
    ])
    func theStreamKeepsTheTvAspectWhateverTheMacShape(mac: Resolution, expected: Resolution) {
        let result = StreamConfigNegotiator.resolution(
            tv: Resolution(width: 1920, height: 1080), mac: mac, profile: .lowLatency)
        #expect(result == expected)
    }

    @Test func picksH264AmongSeveralReceiverCodecs() throws {
        let config = try StreamConfigNegotiator.negotiate(
            tvDisplay: tv, tvVideoCodecs: ["hevc", "h264"], macDisplay: mac, profile: .lowLatency)
        #expect(config.codec == "h264")
    }

    @Test(arguments: [[], ["hevc"], ["H264x"]] as [[String]])
    func failsWhenReceiverCannotDecodeH264(codecs: [String]) {
        #expect(throws: StreamNegotiationError.noCommonVideoCodec) {
            try StreamConfigNegotiator.negotiate(
                tvDisplay: tv, tvVideoCodecs: codecs, macDisplay: mac, profile: .lowLatency)
        }
    }
}
