import CastDomain
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import Testing
@testable import CastInfrastructure

private func stream(width: Int, height: Int, fps: Int) -> StreamConfig {
    StreamConfig(
        codec: "h264", resolution: Resolution(width: width, height: height), fps: fps,
        bitrate: 12_000_000, maxBitrate: 12_000_000)
}

/// A screen sample buffer as ScreenCaptureKit hands it out: a 420v image, a presentation time and,
/// when `status` is given, the SCStreamFrameInfo.status attachment.
func screenSample(status: SCFrameStatus?, pts: CMTime = CMTime(value: 3, timescale: 2)) throws -> CMSampleBuffer {
    var pixelBuffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pixelBuffer)
    let image = try #require(pixelBuffer)
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: image, formatDescriptionOut: &format)
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: pts, decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: image, formatDescription: try #require(format),
        sampleTiming: &timing, sampleBufferOut: &sample)
    let buffer = try #require(sample)
    if let status {
        let attachments = try #require(CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true))
        let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
        let key = SCStreamFrameInfo.status.rawValue as CFString
        let value = NSNumber(value: status.rawValue)
        withExtendedLifetime((key, value)) {
            CFDictionarySetValue(
                dictionary, Unmanaged.passUnretained(key).toOpaque(), Unmanaged.passUnretained(value).toOpaque())
        }
    }
    return buffer
}

@Suite struct SCKCaptureMappingTests {
    @Test func stretchingFillsTheStreamFromTheWholeDisplay() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60))

        let configuration = SCKCaptureMapping.streamConfiguration(
            for: capture, displaySize: Resolution(width: 1470, height: 956))

        #expect(configuration.sourceRect == .zero)
        #expect(configuration.preservesAspectRatio == false)
    }

    @Test func croppingCapturesTheCentredRegionOfTheStreamAspect() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60), fit: .crop)

        let configuration = SCKCaptureMapping.streamConfiguration(
            for: capture, displaySize: Resolution(width: 1470, height: 956))

        #expect(configuration.sourceRect == CGRect(x: 0, y: 64.5625, width: 1470, height: 826.875))
        #expect(configuration.preservesAspectRatio == false)
    }

    @Test(arguments: [(1920, 1080, 60), (3840, 2160, 30)])
    func streamConfigurationCapturesAtTheNegotiatedSizeAndRate(width: Int, height: Int, fps: Int) {
        let capture = CaptureConfiguration(for: stream(width: width, height: height, fps: fps))

        let configuration = SCKCaptureMapping.streamConfiguration(for: capture, displaySize: Resolution(width: 1470, height: 956))

        #expect(configuration.width == width)
        #expect(configuration.height == height)
        #expect(configuration.minimumFrameInterval == CMTime(value: 1, timescale: CMTimeScale(fps)))
    }

    @Test func streamConfigurationDelivers420vWithTheCursorThroughAThreeSurfaceQueue() {
        let capture = CaptureConfiguration(for: stream(width: 1920, height: 1080, fps: 60))

        let configuration = SCKCaptureMapping.streamConfiguration(for: capture, displaySize: Resolution(width: 1470, height: 956))

        #expect(configuration.pixelFormat == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(configuration.showsCursor)
        #expect(configuration.queueDepth == 3)
        #expect(configuration.capturesAudio == false)
        #expect(configuration.colorMatrix == kCVImageBufferYCbCrMatrix_ITU_R_709_2)
    }

    @Test(arguments: [
        (SCFrameStatus.complete, CaptureFrameStatus.complete),
        (.idle, .idle),
        (.blank, .blank),
        (.suspended, .suspended),
        (.started, .started),
        (.stopped, .stopped),
    ])
    func everyFrameStatusHasADomainMeaning(status: SCFrameStatus, expected: CaptureFrameStatus) {
        #expect(SCKCaptureMapping.frameStatus(status) == expected)
    }

    @Test func aCompleteSampleBecomesACapturedFrameStampedInMicroseconds() throws {
        let sample = try screenSample(status: .complete, pts: CMTime(value: 3, timescale: 2))

        let frame = try #require(SCKCaptureMapping.capturedFrame(from: sample))

        #expect(frame.presentationTimeUs == 1_500_000)
        #expect(CVPixelBufferGetPixelFormatType(frame.image.pixelBuffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    }

    @Test(arguments: [SCFrameStatus.idle, .blank, .suspended, .started, .stopped])
    func aSampleWithoutANewImageIsSkipped(status: SCFrameStatus) throws {
        #expect(SCKCaptureMapping.capturedFrame(from: try screenSample(status: status)) == nil)
    }

    @Test func aSampleWithoutAStatusIsSkipped() throws {
        #expect(SCKCaptureMapping.capturedFrame(from: try screenSample(status: nil)) == nil)
    }

    @Test func aSampleWithoutAValidTimeIsSkipped() throws {
        #expect(SCKCaptureMapping.capturedFrame(from: try screenSample(status: .complete, pts: .invalid)) == nil)
    }
}
