import Foundation

/// Sample conversion of the audio payload (docs/protocol.md §3.3; vectors `specs/vectors/pcm_convert.json`):
/// Float32 planar, as ScreenCaptureKit delivers it, to signed 16-bit little-endian interleaved.
public enum PCMConverter {
    /// The scale is 32767, not 32768: +1.0 and -1.0 map to +-32767, so the conversion is symmetric
    /// and a sample never differs from its negation by more than the sign.
    static let fullScale: Float = 32_767

    /// Clips to [-1, 1], scales and rounds half away from zero. NaN is silence.
    public static func sample(_ value: Float) -> Int16 {
        guard !value.isNaN else { return 0 }
        let clipped = min(max(value, -1), 1)
        return Int16((clipped * fullScale).rounded(.toNearestOrAwayFromZero))
    }

    /// Frame 0 of every channel, then frame 1, ... Channels of unequal length are cut to the
    /// shortest, so the output is always whole frames.
    public static func s16leInterleaved(planar channels: [[Float]]) -> Data {
        let frames = channels.map(\.count).min() ?? 0
        var data = Data(capacity: frames * channels.count * MemoryLayout<Int16>.size)
        for frame in 0..<frames {
            for channel in channels {
                let bits = UInt16(bitPattern: sample(channel[frame]))
                data.append(UInt8(truncatingIfNeeded: bits))
                data.append(UInt8(truncatingIfNeeded: bits >> 8))
            }
        }
        return data
    }
}
