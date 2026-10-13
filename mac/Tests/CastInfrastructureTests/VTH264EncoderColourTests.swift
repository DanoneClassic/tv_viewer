import CastDomain
import CastProtocol
import CoreVideo
import Foundation
import Testing
@testable import CastInfrastructure

/// T8.3 (docs/protocol.md §3.2): whatever the captured buffer says about its colour, the stream's
/// SPS announces BT.709 limited range, so the TV does not show video range as full range.
@Suite(.timeLimit(.minutes(1))) struct VTH264EncoderColourTests {
    private static let settings = EncoderSettings(
        for: StreamConfig(
            codec: "h264", resolution: Resolution(width: 320, height: 180), fps: 30,
            bitrate: 2_000_000, maxBitrate: 2_000_000))

    /// A grey 420v frame, optionally tagged with the BT.601 matrix and primaries.
    private static func frame(taggedAs601: Bool) throws -> CapturedFrame<PixelBufferImage> {
        var created: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &created)
        let buffer = try #require(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)
            memset(base, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        if taggedAs601 {
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, .shouldPropagate)
            CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_SMPTE_C, .shouldPropagate)
        }
        return CapturedFrame(image: PixelBufferImage(pixelBuffer: buffer), presentationTimeUs: 0)
    }

    @Test(arguments: [false, true])
    func theFirstSpsSaysBt709LimitedRange(taggedAs601: Bool) async throws {
        let encoder = try VTH264Encoder(settings: Self.settings)
        defer { encoder.invalidate() }

        let first = try #require(try await encoder.encode(try Self.frame(taggedAs601: taggedAs601), forceKeyframe: true))
        let sps = try #require(first.parameterSets.first)
        let signal = try #require(try SequenceParameterSet.videoSignal(ofNAL: sps))

        #expect(!signal.fullRange, "video_full_range_flag = 0")
        #expect(signal.colour == ColourDescription(primaries: 1, transfer: 1, matrix: 1))
    }

    @Test func aCapturedBufferIsTaggedBt709() throws {
        let buffer = try Self.frame(taggedAs601: true).image.pixelBuffer

        PixelBufferColour.tagBT709(buffer)

        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) as? String
            == kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String)
        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferColorPrimariesKey, nil) as? String
            == kCVImageBufferColorPrimaries_ITU_R_709_2 as String)
        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferTransferFunctionKey, nil) as? String
            == kCVImageBufferTransferFunction_ITU_R_709_2 as String)
    }
}
