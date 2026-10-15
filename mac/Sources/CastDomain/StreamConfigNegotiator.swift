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

    /// The largest rectangle with the TV's aspect ratio inside the smallest of the TV display, the
    /// profile limit and the Mac display on each side (ADR-009), so the picture fills the TV without bars.
    /// Integer arithmetic only: floating point would turn exact fits (e.g. 1080.0) into 1079.
    public static func resolution(tv: Resolution, mac: Resolution, profile: StreamProfile) -> Resolution {
        let boxW = min(tv.width, profile.maxResolution.width, mac.width)
        let boxH = min(tv.height, profile.maxResolution.height, mac.height)
        if boxW * tv.height <= boxH * tv.width {
            return Resolution(width: evenDown(boxW), height: evenDown(boxW * tv.height / tv.width))
        }
        return Resolution(width: evenDown(boxH * tv.width / tv.height), height: evenDown(boxH))
    }

    private static func evenDown(_ value: Int) -> Int {
        value - value % 2
    }
}
