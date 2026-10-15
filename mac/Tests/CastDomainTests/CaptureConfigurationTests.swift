import Testing
import CastDomain

private func stream(width: Int, height: Int, fps: Int) -> StreamConfig {
    StreamConfig(
        codec: "h264", resolution: Resolution(width: width, height: height), fps: fps,
        bitrate: 12_000_000, maxBitrate: 12_000_000)
}

@Suite
struct CaptureConfigurationTests {
    @Test(arguments: [(1920, 1080, 60), (3840, 2160, 30), (1728, 1116, 60)])
    func capturesAtTheNegotiatedSizeAndFrameRate(width: Int, height: Int, fps: Int) {
        let capture = CaptureConfiguration(for: stream(width: width, height: height, fps: fps))

        #expect(capture.size == Resolution(width: width, height: height))
        #expect(capture.framesPerSecond == fps)
    }

    @Test(arguments: [(60, 1, 60), (30, 1, 30)])
    func minimumFrameIntervalIsOneFrameAtTheStreamRate(fps: Int, value: Int64, timescale: Int32) {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: fps))

        #expect(capture.minimumFrameInterval == FrameInterval(value: value, timescale: timescale))
    }

    @Test func capturesBiPlanarVideoRangeYUVThatTheEncoderTakesWithoutConversion() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60))

        #expect(capture.pixelFormat == .yuv420VideoRange)
        // kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange is the FourCC '420v'.
        #expect(CapturePixelFormat.yuv420VideoRange.fourCC == 0x3432_3076)
    }

    @Test func showsTheCursorBecauseMirroringWithoutAPointerIsUnusable() {
        #expect(CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60)).showsCursor)
    }

    @Test func keepsAThreeSurfaceQueueSoCaptureNeverWaitsOnTheEncoder() {
        #expect(CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60)).queueDepth == 3)
    }

    @Test func capturesTheMainDisplayUnlessAnotherIsChosen() {
        let config = stream(width: 1920, height: 1080, fps: 60)

        #expect(CaptureConfiguration(for: config).displayId == nil)
        #expect(CaptureConfiguration(for: config, displayId: 7).displayId == 7)
    }
}

@Suite
struct CaptureDisplayChoiceTests {
    private static let main: UInt32 = 1
    private static let config = StreamConfig(
        codec: "h264", resolution: Resolution(width: 1920, height: 1080), fps: 60,
        bitrate: 12_000_000, maxBitrate: 12_000_000)

    @Test(arguments: [
        ([UInt32(4), 1, 7], UInt32(1)),
        ([4, 7], 4),
        ([], nil),
    ] as [([UInt32], UInt32?)])
    func withoutAChoiceTheMainDisplayIsCapturedOrElseTheFirst(available: [UInt32], chosen: UInt32?) {
        let capture = CaptureConfiguration(for: Self.config)

        #expect(capture.display(among: available, main: Self.main) == chosen)
    }

    @Test(arguments: [
        ([UInt32(4), 1, 7], UInt32(7)),
        ([4, 1], nil),
    ] as [([UInt32], UInt32?)])
    func aChosenDisplayIsCapturedOnlyWhileItIsConnected(available: [UInt32], chosen: UInt32?) {
        let capture = CaptureConfiguration(for: Self.config, displayId: 7)

        #expect(capture.display(among: available, main: Self.main) == chosen)
    }

    @Test func stretchingTakesTheWholeDisplay() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60))

        #expect(capture.fit == .stretch)
        #expect(capture.sourceRegion(ofDisplay: Resolution(width: 1470, height: 956)) == nil)
    }

    /// 16:10 into 16:9: the full width stays, the missing height is cut equally from top and bottom.
    @Test func croppingATallerDisplayKeepsTheWidthAndTrimsTopAndBottom() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60), fit: .crop)

        let region = capture.sourceRegion(ofDisplay: Resolution(width: 1470, height: 956))

        #expect(region == CaptureRegion(x: 0, y: 64.5625, width: 1470, height: 826.875))
    }

    /// An ultrawide display into 16:9: the full height stays, the sides are cut equally.
    @Test func croppingAWiderDisplayKeepsTheHeightAndTrimsTheSides() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60), fit: .crop)

        let region = capture.sourceRegion(ofDisplay: Resolution(width: 3440, height: 1440))

        #expect(region == CaptureRegion(x: 440, y: 0, width: 2560, height: 1440))
    }

    @Test func croppingADisplayOfTheStreamAspectTakesItWhole() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60), fit: .crop)

        let region = capture.sourceRegion(ofDisplay: Resolution(width: 2560, height: 1440))

        #expect(region == CaptureRegion(x: 0, y: 0, width: 2560, height: 1440))
    }
}
