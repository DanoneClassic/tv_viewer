import Foundation

/// H.264 profiles the sender uses. Low-latency rate control accepts only the constrained ones.
public enum H264Profile: Sendable, Equatable {
    case constrainedHigh
}

/// Average bitrate plus a hard cap on bytes per window, as the encoder takes them. Used at
/// start and for every bitrate change (docs/protocol.md §5.1: no encoder restart).
public struct RateControl: Sendable, Equatable {
    /// Peak allowance over the average within one window.
    static let peakNumerator = 3
    static let peakDenominator = 2

    public let averageBitrate: Int
    public let dataRateLimitBytes: Int
    public let dataRateLimitSeconds: Int

    public init(bitrate: Int) {
        averageBitrate = bitrate
        dataRateLimitBytes = bitrate * Self.peakNumerator / Self.peakDenominator / 8
        dataRateLimitSeconds = 1
    }
}

/// How the video encoder is set up (T4.2), as plain data; the VideoToolbox adapter only copies it.
public struct EncoderSettings: Sendable, Equatable {
    /// docs/protocol.md §3.2: a keyframe every 10 s (a periodic IDR is the largest frame; loss recovery uses KEYFRAME_REQUEST).
    static let keyframeIntervalSeconds = 10

    public let size: Resolution
    public let expectedFrameRate: Int
    public let profile: H264Profile
    public let realTime: Bool
    public let allowsFrameReordering: Bool
    public let lowLatencyRateControl: Bool
    public let maxKeyframeIntervalSeconds: Int
    public let maxKeyframeIntervalFrames: Int
    public let rateControl: RateControl

    public init(for stream: StreamConfig) {
        size = stream.resolution
        expectedFrameRate = stream.fps
        profile = .constrainedHigh
        realTime = true
        allowsFrameReordering = false
        lowLatencyRateControl = true
        maxKeyframeIntervalSeconds = Self.keyframeIntervalSeconds
        maxKeyframeIntervalFrames = stream.fps * Self.keyframeIntervalSeconds
        rateControl = RateControl(bitrate: stream.bitrate)
    }
}
