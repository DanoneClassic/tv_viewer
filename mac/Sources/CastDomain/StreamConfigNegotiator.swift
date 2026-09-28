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
        case .quality: 35_000_000
        }
    }
}

/// Pure negotiation of the stream parameters (docs/protocol.md section 5.3).
public enum StreamConfigNegotiator {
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
