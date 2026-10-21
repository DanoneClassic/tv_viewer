import CastDomain
import CoreVideo
import Foundation
import Testing
@testable import CastInfrastructure

private let width = 1920
private let height = 1080
private let fps = 60
private let bitrate = 12_000_000

private let settings = EncoderSettings(
    for: StreamConfig(
        codec: "h264", resolution: Resolution(width: width, height: height), fps: fps,
        bitrate: bitrate, maxBitrate: bitrate))

/// The rate control before the 100 ms window: only the one-second cap.
private let oneSecondCapOnly = RateControl(
    averageBitrate: bitrate, dataRateLimits: [DataRateLimit(bytes: bitrate * 3 / 2 / 8, windowMs: 1_000)])

/// A deterministic generator, so both runs encode exactly the same picture.
private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A 1080p 420v frame of dense noise in luma and chroma: the worst case for an IDR's size.
/// `index` shifts the noise, so every frame carries new detail.
private func noiseFrame(_ index: Int) throws -> CapturedFrame<PixelBufferImage> {
    var created: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &created)
    let buffer = try #require(created)
    CVPixelBufferLockBaseAddress(buffer, [])
    var random = SplitMix64(state: UInt64(index))
    for plane in 0..<2 {
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, plane))
        let count = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) * CVPixelBufferGetHeightOfPlane(buffer, plane)
        let words = base.bindMemory(to: UInt64.self, capacity: count / 8)
        for word in 0..<count / 8 { words[word] = random.next() }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return CapturedFrame(image: PixelBufferImage(pixelBuffer: buffer), presentationTimeUs: Int64(index) * 1_000_000 / Int64(fps))
}

/// Encodes 20 noise frames, the first forced to be an IDR, and returns the IDR's size in bytes.
private func keyframeSize(rate: RateControl?) async throws -> Int {
    let encoder = try VTH264Encoder(settings: settings)
    defer { encoder.invalidate() }
    if let rate { try encoder.setRate(rate) }
    var sizes: [Int] = []
    for index in 0..<20 {
        let encoded = try await encoder.encode(try noiseFrame(index), forceKeyframe: index == 0)
        if let encoded, encoded.isKeyframe { sizes.append(encoded.data.count + encoded.parameterSets.map(\.count).reduce(0, +)) }
    }
    return try #require(sizes.first)
}

/// Measured on this Mac's hardware encoder (Apple M2, macOS 15.7): in low-latency rate control
/// VideoToolbox accepts `DataRateLimits` (status 0) but ignores it, the one-second and the
/// 100 ms window alike; the IDR is byte-identical with and without. The 100 ms window stays
/// configured for encoders that honour it, and the periodic IDR was made rare instead (§3.2).
/// This measurement pins only that the window never makes an IDR larger; the sizes are in the
/// expectation's message when it fails. Run it with `make measure-mac`.
@Suite(.serialized, .timeLimit(.minutes(1))) struct VTH264EncoderKeyframeSizeTests {
    @Test func theHundredMillisecondWindowNeverEnlargesTheKeyframe() async throws {
        let unbounded = try await keyframeSize(rate: oneSecondCapOnly)
        let bounded = try await keyframeSize(rate: nil)

        #expect(bounded > 0)
        #expect(bounded <= unbounded, "IDR 1080p60 @ 12 Mbps, noise: one-second cap only = \(unbounded) B, with 100 ms window = \(bounded) B")
    }
}
