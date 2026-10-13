import Foundation

/// Quality profile from docs/protocol.md section 5.2.
public enum StreamProfile: String, Sendable, CaseIterable {
    case lowLatency
    case balanced
    case quality

    public var maxResolution: Resolution {
        switch self {
        case .lowLatency, .balanced: Resolution(width: 1920, height: 1080)
        case .quality: Resolution(width: 3840, height: 2160)
        }
    }

    public var fps: Int {
        self == .quality ? 30 : 60
    }

    public var maxBitrate: Int {
        switch self {
        case .lowLatency: 12_000_000
        case .balanced: 20_000_000
        case .quality: 50_000_000
        }
    }
}

/// Video parameters for STREAM_START / STREAM_RECONFIGURE.
public struct StreamConfig: Sendable, Equatable {
    public let codec: String
    public let resolution: Resolution
    public let fps: Int
    public let bitrate: Int
    public let maxBitrate: Int

    public init(codec: String, resolution: Resolution, fps: Int, bitrate: Int, maxBitrate: Int) {
        self.codec = codec
        self.resolution = resolution
        self.fps = fps
        self.bitrate = bitrate
        self.maxBitrate = maxBitrate
    }
}

public enum StreamNegotiationError: Error, Sendable, Equatable {
    case noCommonVideoCodec
}

/// Pure negotiation of the stream parameters (docs/protocol.md section 5.3).
public enum StreamConfigNegotiator {
    /// The only codec the sender encodes (protocol v1).
    static let codec = "h264"

    /// Starts at the profile's bitrate ceiling; the AIMD controller lowers it if the link needs it.
    public static func negotiate(
        tvDisplay: Resolution,
        tvVideoCodecs: [String],
        macDisplay: Resolution,
        profile: StreamProfile
    ) throws -> StreamConfig {
        guard tvVideoCodecs.contains(codec) else { throw StreamNegotiationError.noCommonVideoCodec }
        return StreamConfig(
            codec: codec,
            resolution: resolution(tv: tvDisplay, mac: macDisplay, profile: profile),
            fps: profile.fps,
            bitrate: profile.maxBitrate,
            maxBitrate: profile.maxBitrate)
    }

    /// The smaller of TV display, Mac display and profile limit, keeping the Mac aspect ratio.
    /// Integer arithmetic only: floating point would turn exact fits (e.g. 1080.0) into 1079.
    public static func resolution(tv: Resolution, mac: Resolution, profile: StreamProfile) -> Resolution {
        let limitW = min(tv.width, profile.maxResolution.width)
        let limitH = min(tv.height, profile.maxResolution.height)
        guard mac.width > limitW || mac.height > limitH else {
            return Resolution(width: evenDown(mac.width), height: evenDown(mac.height))
        }
        if limitW * mac.height <= limitH * mac.width {
            return Resolution(width: evenDown(limitW), height: evenDown(mac.height * limitW / mac.width))
        }
        return Resolution(width: evenDown(mac.width * limitH / mac.height), height: evenDown(limitH))
    }

    private static func evenDown(_ value: Int) -> Int {
        value - value % 2
    }
}
