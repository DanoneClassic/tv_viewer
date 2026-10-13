import CastDomain
import Testing

private let video = StreamConfig(
    codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60, bitrate: 12_000_000, maxBitrate: 12_000_000
)
private let lossy = ReceiverReport(received: 90, lost: 10, lateFrames: 0)
private let clean = ReceiverReport(received: 100, lost: 0, lateFrames: 0)

private func video(bitrate: Int, maxBitrate: Int = 12_000_000) -> StreamConfig {
    StreamConfig(codec: "h264", resolution: video.resolution, fps: 60, bitrate: bitrate, maxBitrate: maxBitrate)
}

/// docs/protocol.md §5.1: receiver reports drive the bitrate of the running stream, and every
/// change becomes a STREAM_RECONFIGURE with the rest of the video settings unchanged.
@Suite struct StreamAdaptationTests {
    @Test func aLossyReportLowersTheBitrateAndKeepsTheOtherSettings() {
        var sut = StreamAdaptation(video: video)

        #expect(sut.apply(lossy) == video(bitrate: 9_600_000))
    }

    @Test(arguments: [clean, ReceiverReport(received: 0, lost: 0, lateFrames: 3)])
    func aReportThatLeavesTheBitrateAloneAsksForNoReconfigure(report: ReceiverReport) {
        var sut = StreamAdaptation(video: video)

        #expect(sut.apply(report) == nil)
    }

    @Test func eachChangeStartsFromThePreviousOne() {
        var sut = StreamAdaptation(video: video)
        sut.apply(lossy)

        #expect(sut.apply(lossy) == video(bitrate: 7_680_000))
    }

    /// The cap is the negotiated stream's maxBitrate (the profile's), not a fixed profile.
    @Test(arguments: [
        (11_000_000, 12_000_000, 12_000_000),
        (19_000_000, 20_000_000, 20_000_000),
        (20_000_000, 35_000_000, 21_000_000),
    ])
    func threeCleanReportsRaiseTheBitrateUpToTheStreamsMax(bitrate: Int, maxBitrate: Int, raised: Int) {
        var sut = StreamAdaptation(video: video(bitrate: bitrate, maxBitrate: maxBitrate))
        sut.apply(clean)
        sut.apply(clean)

        #expect(sut.apply(clean) == video(bitrate: raised, maxBitrate: maxBitrate))
    }

    @Test func atTheMaxCleanReportsAskForNoReconfigure() {
        var sut = StreamAdaptation(video: video)

        #expect([sut.apply(clean), sut.apply(clean), sut.apply(clean)] == [nil, nil, nil])
    }
}
