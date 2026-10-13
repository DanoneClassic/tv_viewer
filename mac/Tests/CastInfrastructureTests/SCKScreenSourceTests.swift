import CastDomain
import CoreGraphics
import CoreVideo
import Testing
@testable import CastInfrastructure

/// Real ScreenCaptureKit capture. It needs the Screen Recording permission for the test runner
/// (System Settings > Privacy & Security > Screen Recording), so it only runs where it is granted.
@Suite(
    .enabled(if: CGPreflightScreenCaptureAccess(), "needs the Screen Recording permission"),
    .timeLimit(.minutes(1))
)
struct SCKScreenSourceTests {
    private static let small = CaptureConfiguration(
        for: StreamConfig(
            codec: "h264", resolution: Resolution(width: 640, height: 360), fps: 30,
            bitrate: 2_000_000, maxBitrate: 2_000_000))

    @Test func capturesTheMainDisplayAs420vAtTheConfiguredSize() async throws {
        let source = SCKScreenSource()
        let sink = FrameSink<PixelBufferImage>()

        try await source.start(Self.small, into: sink)
        var frames = sink.frames.makeAsyncIterator()
        let first = try await frames.next()
        await source.stop()

        let image = try #require(first).image.pixelBuffer
        #expect(CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(CVPixelBufferGetWidth(image) == 640)
        #expect(CVPixelBufferGetHeight(image) == 360)
    }

    @Test func aDisplayThatIsNotConnectedCannotBeCaptured() async throws {
        let source = SCKScreenSource()
        let missing = CaptureConfiguration(
            for: StreamConfig(
                codec: "h264", resolution: Resolution(width: 640, height: 360), fps: 30,
                bitrate: 2_000_000, maxBitrate: 2_000_000),
            displayId: UInt32.max)

        await #expect(throws: ScreenCaptureError.noDisplay) {
            try await source.start(missing, into: FrameSink<PixelBufferImage>())
        }
    }

    @Test func stoppingTwiceIsHarmless() async throws {
        let source = SCKScreenSource()

        try await source.start(Self.small, into: FrameSink<PixelBufferImage>())
        await source.stop()
        await source.stop()
    }
}
