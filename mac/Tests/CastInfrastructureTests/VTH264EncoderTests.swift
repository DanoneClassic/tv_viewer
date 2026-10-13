import CastDomain
import CastProtocol
import CoreVideo
import Foundation
import Testing
@testable import CastInfrastructure

private let small = EncoderSettings(
    for: StreamConfig(
        codec: "h264", resolution: Resolution(width: 320, height: 180), fps: 30,
        bitrate: 2_000_000, maxBitrate: 2_000_000))

/// A 420v frame of the test size whose luma is `shade`, so consecutive frames differ.
private func frame(_ index: Int, shade: UInt8? = nil) throws -> CapturedFrame<PixelBufferImage> {
    var created: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
    CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &created)
    let buffer = try #require(created)
    CVPixelBufferLockBaseAddress(buffer, [])
    for (plane, fill) in [(0, shade ?? UInt8(truncatingIfNeeded: index * 37)), (1, 128)] {
        let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)
        memset(base, Int32(fill), CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane))
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return CapturedFrame(image: PixelBufferImage(pixelBuffer: buffer), presentationTimeUs: Int64(index) * 33_333)
}

private func nalTypes(of encoded: EncodedFrame) throws -> [UInt8] {
    let annexB = try AnnexB.convert(avcc: encoded.data, nalLengthSize: encoded.nalLengthSize, parameterSets: encoded.parameterSets)
    let bytes = [UInt8](annexB)
    return bytes.indices.dropLast(4).compactMap { index in
        bytes[index..<index + 4] == [0, 0, 0, 1] ? bytes[index + 4] & 0x1f : nil
    }
}

private let sps: UInt8 = 7
private let pps: UInt8 = 8
private let idr: UInt8 = 5
private let nonIdrSlice: UInt8 = 1

/// Real VideoToolbox H.264 encoding of synthetic frames; every Mac has an H.264 encoder.
@Suite(.serialized, .timeLimit(.minutes(1))) struct VTH264EncoderTests {
    @Test func theFirstFrameIsAnIDRPrecededBySPSAndPPS() async throws {
        let encoder = try VTH264Encoder(settings: small)
        defer { encoder.invalidate() }

        let first = try #require(try await encoder.encode(try frame(0), forceKeyframe: true))

        #expect(first.isKeyframe)
        #expect(first.nalLengthSize == 4)
        #expect(first.parameterSets.compactMap(\.first).map { $0 & 0x1f } == [sps, pps])
        let types = try nalTypes(of: first)
        #expect(types.prefix(2) == [sps, pps])
        #expect(types.contains(idr))
    }

    @Test func laterFramesArePFramesWithoutParameterSets() async throws {
        let encoder = try VTH264Encoder(settings: small)
        defer { encoder.invalidate() }
        _ = try await encoder.encode(try frame(0), forceKeyframe: true)

        var later: [EncodedFrame] = []
        for index in 1...3 {
            if let encoded = try await encoder.encode(try frame(index), forceKeyframe: false) { later.append(encoded) }
        }

        #expect(!later.isEmpty)
        #expect(later.allSatisfy { !$0.isKeyframe && $0.parameterSets.isEmpty })
        // SEI NALs may ride along; what matters is non-IDR slices and no IDR.
        #expect(try later.allSatisfy { let types = try nalTypes(of: $0); return types.contains(nonIdrSlice) && !types.contains(idr) })
    }

    /// docs/protocol.md §5.4: KEYFRAME_REQUEST makes the next encoded frame an IDR.
    @Test func aForcedFrameMidStreamIsAnIDRWithParameterSets() async throws {
        let encoder = try VTH264Encoder(settings: small)
        defer { encoder.invalidate() }
        for index in 0...3 { _ = try await encoder.encode(try frame(index), forceKeyframe: index == 0) }

        let forced = try #require(try await encoder.encode(try frame(4), forceKeyframe: true))

        let types = try nalTypes(of: forced)
        #expect(forced.isKeyframe)
        #expect(types.prefix(2) == [sps, pps])
        #expect(types.contains(idr))
    }

    @Test func theEncodedFrameKeepsItsPresentationTime() async throws {
        let encoder = try VTH264Encoder(settings: small)
        defer { encoder.invalidate() }

        let encoded = try #require(try await encoder.encode(try frame(7), forceKeyframe: true))

        #expect(encoded.presentationTimeUs == 7 * 33_333)
    }

    /// docs/protocol.md §5.1: bitrate changes are property updates; the encoder is never restarted,
    /// so no keyframe is needed afterwards.
    @Test func aBitrateChangeKeepsTheStreamGoingWithoutAKeyframe() async throws {
        let encoder = try VTH264Encoder(settings: small)
        defer { encoder.invalidate() }
        _ = try await encoder.encode(try frame(0), forceKeyframe: true)

        try encoder.setRate(RateControl(bitrate: 1_000_000))
        let next = try #require(try await encoder.encode(try frame(1), forceKeyframe: false))

        #expect(next.isKeyframe == false)
    }

    @Test func anInvalidatedEncoderRefusesFrames() async throws {
        let encoder = try VTH264Encoder(settings: small)

        encoder.invalidate()

        await #expect(throws: VideoEncoderError.self) {
            _ = try await encoder.encode(try frame(0), forceKeyframe: true)
        }
    }
}
