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

    /// A stream starts here at most: a weak receiver drops packets when 50 Mbps arrives at once, while
    /// climbing from a safe rate costs only a few seconds (AIMD, docs/protocol.md section 5.1).
    public static let safeStartBitrate = 12_000_000

    /// Starts at the lower of the profile's ceiling and `safeStartBitrate`; AIMD climbs to the ceiling.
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
            bitrate: min(profile.maxBitrate, safeStartBitrate),
            maxBitrate: profile.maxBitrate)
    }

    /// The largest rectangle with the TV's aspect ratio inside the smallest of the TV display, the
    /// profile limit and the Mac display on each side (ADR-009), so the picture fills the TV without bars.
    /// Integer arithmetic only: floating point would turn exact fits (e.g. 1080.0) into 1079.
    public static func resolution(tv: Resolution, mac: Resolution, profile: StreamProfile) -> Resolution {
        fit(tv, width: min(tv.width, profile.maxResolution.width, mac.width),
            height: min(tv.height, profile.maxResolution.height, mac.height))
    }

    /// The rungs of docs/protocol.md §5.1 "Pixel-rate adaptation", from the negotiated stream down:
    /// the same picture at 30 fps, then the largest TV-shaped picture at most 720 lines tall at
    /// 30 fps. A rung that would not lower the pixel rate is left out. Each rung's bitrate (and
    /// ceiling) is the negotiated one scaled by the pixel rate, but not below the AIMD floor; it starts at
    /// the lower of that ceiling and `safeStartBitrate`.
    public static func ladder(from negotiated: StreamConfig, tv: Resolution) -> [StreamConfig] {
        let resolution = negotiated.resolution
        let small = resolution.height > lowRungHeight ? fit(tv, width: resolution.width, height: lowRungHeight) : resolution
        let candidates = [(resolution, min(negotiated.fps, lowRungFps)), (small, lowRungFps)]
        var rungs = [negotiated]
        for (size, fps) in candidates where pixelRate(size, fps) < pixelRate(rungs[rungs.count - 1]) {
            rungs.append(scaled(negotiated, to: size, fps: fps))
        }
        return rungs
    }

    static let lowRungFps = 30
    static let lowRungHeight = 720

    private static func scaled(_ negotiated: StreamConfig, to size: Resolution, fps: Int) -> StreamConfig {
        let ceiling = max(
            BitrateController.floorBitrate,
            negotiated.maxBitrate * pixelRate(size, fps) / pixelRate(negotiated))
        return StreamConfig(
            codec: negotiated.codec, resolution: size, fps: fps,
            bitrate: min(ceiling, safeStartBitrate), maxBitrate: ceiling)
    }

    private static func pixelRate(_ config: StreamConfig) -> Int {
        pixelRate(config.resolution, config.fps)
    }

    private static func pixelRate(_ size: Resolution, _ fps: Int) -> Int {
        size.width * size.height * fps
    }

    /// The largest rectangle with the shape of `shape` inside `width` × `height`, with even sides.
    private static func fit(_ shape: Resolution, width boxW: Int, height boxH: Int) -> Resolution {
        if boxW * shape.height <= boxH * shape.width {
            return Resolution(width: evenDown(boxW), height: evenDown(boxW * shape.height / shape.width))
        }
        return Resolution(width: evenDown(boxH * shape.width / shape.height), height: evenDown(boxH))
    }

    private static func evenDown(_ value: Int) -> Int {
        value - value % 2
    }
}
