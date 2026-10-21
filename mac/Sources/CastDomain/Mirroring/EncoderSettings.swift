import Foundation

/// H.264 profiles the sender uses. Low-latency rate control accepts only the constrained ones.
public enum H264Profile: Sendable, Equatable {
    case constrainedHigh
}

/// At most `bytes` within any window of `windowMs`.
public struct DataRateLimit: Sendable, Equatable {
    public let bytes: Int
    public let windowMs: Int

    public init(bytes: Int, windowMs: Int) {
        self.bytes = bytes
        self.windowMs = windowMs
    }
}

/// Average bitrate plus hard caps on bytes per window, as the encoder takes them. Used at
/// start and for every bitrate change (docs/protocol.md §5.1: no encoder restart).
public struct RateControl: Sendable, Equatable {
    public let averageBitrate: Int
    public let dataRateLimits: [DataRateLimit]

    /// 1.5 × the average within any second, so a scene cut does not starve; 2 × the average
    /// within any 100 ms, meant to bound an IDR: a full-quality 1080p IDR in one burst is more
    /// than a slow TV decoder and its 100 ms reassembly window (§4.5) can take. The 100 ms window
    /// bounds an IDR only where the encoder honours it: VideoToolbox's low-latency rate control
    /// ignores it (VTH264EncoderKeyframeSizeTests), so there sender pacing (SendSchedule) and the
    /// keyframe hold-off are what protect the TV.
    public init(bitrate: Int) {
        let bytesPerSecond = bitrate / 8
        self.init(
            averageBitrate: bitrate,
            dataRateLimits: [
                DataRateLimit(bytes: bytesPerSecond * 3 / 2, windowMs: 1_000),
                DataRateLimit(bytes: bytesPerSecond / 10 * 2, windowMs: 100),
            ])
    }

    public init(averageBitrate: Int, dataRateLimits: [DataRateLimit]) {
        self.averageBitrate = averageBitrate
        self.dataRateLimits = dataRateLimits
    }
}

/// How the video encoder is set up (T4.2), as plain data; the VideoToolbox adapter only copies it.
public struct EncoderSettings: Sendable, Equatable {
    /// docs/protocol.md §3.2: a keyframe every 60 s. A periodic IDR is the largest frame and, on a
    /// LAN, pure cost (loss recovery uses KEYFRAME_REQUEST); VideoToolbox ignores DataRateLimits in
    /// low-latency mode, so its size cannot be bounded and it is made rare instead.
    static let keyframeIntervalSeconds = 60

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
