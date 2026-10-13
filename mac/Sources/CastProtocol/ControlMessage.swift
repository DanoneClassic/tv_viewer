import Foundation

// MARK: - Payload types (docs/protocol.md §2.2)

/// HELLO `intent` (ADR-007); a missing one means `user`.
public enum HelloIntent: String, Codable, Sendable, Equatable {
    case user
    case reconnect
}

public struct HelloPayload: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var deviceId: String
    public var deviceName: String
    public var pairingToken: String?
    public var intent: HelloIntent?

    public init(
        protocolVersion: Int, deviceId: String, deviceName: String, pairingToken: String? = nil, intent: HelloIntent? = nil
    ) {
        self.protocolVersion = protocolVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.pairingToken = pairingToken
        self.intent = intent
    }
}

public enum HelloAckStatus: String, Codable, Sendable, Equatable {
    case ok
    case pairingRequired = "pairing_required"
    case versionMismatch = "version_mismatch"
}

public struct DisplayInfo: Codable, Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var refreshHz: Int

    public init(width: Int, height: Int, refreshHz: Int) {
        self.width = width
        self.height = height
        self.refreshHz = refreshHz
    }
}

public struct HelloAckPayload: Codable, Sendable, Equatable {
    public var protocolVersion: Int
    public var deviceId: String
    public var deviceName: String
    public var status: HelloAckStatus
    public var nonce: String?
    public var display: DisplayInfo
    public var videoCodecs: [String]
    public var audioCodecs: [String]

    public init(
        protocolVersion: Int,
        deviceId: String,
        deviceName: String,
        status: HelloAckStatus,
        nonce: String? = nil,
        display: DisplayInfo,
        videoCodecs: [String],
        audioCodecs: [String]
    ) {
        self.protocolVersion = protocolVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.status = status
        self.nonce = nonce
        self.display = display
        self.videoCodecs = videoCodecs
        self.audioCodecs = audioCodecs
    }
}

public struct PairConfirmPayload: Codable, Sendable, Equatable {
    public var proof: String

    public init(proof: String) {
        self.proof = proof
    }
}

public struct PairResultPayload: Codable, Sendable, Equatable {
    public var ok: Bool
    public var pairingToken: String?
    public var attemptsLeft: Int

    public init(ok: Bool, pairingToken: String? = nil, attemptsLeft: Int) {
        self.ok = ok
        self.pairingToken = pairingToken
        self.attemptsLeft = attemptsLeft
    }
}

public struct VideoConfig: Codable, Sendable, Equatable {
    public var codec: String
    public var width: Int
    public var height: Int
    public var fps: Int
    public var bitrate: Int

    public init(codec: String, width: Int, height: Int, fps: Int, bitrate: Int) {
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.bitrate = bitrate
    }
}

public struct AudioConfig: Codable, Sendable, Equatable {
    public var codec: String
    public var sampleRate: Int
    public var channels: Int

    public init(codec: String, sampleRate: Int, channels: Int) {
        self.codec = codec
        self.sampleRate = sampleRate
        self.channels = channels
    }
}

public struct StreamStartPayload: Codable, Sendable, Equatable {
    public var video: VideoConfig
    public var audio: AudioConfig?

    public init(video: VideoConfig, audio: AudioConfig? = nil) {
        self.video = video
        self.audio = audio
    }
}

public struct StreamStartedPayload: Codable, Sendable, Equatable {
    public var mediaPort: Int

    public init(mediaPort: Int) {
        self.mediaPort = mediaPort
    }
}

/// `STREAM_STOP` and `KEYFRAME_REQUEST` carry an empty JSON object `{}`.
public struct EmptyPayload: Codable, Sendable, Equatable {
    public init() {}
}

public struct ReceiverReportPayload: Codable, Sendable, Equatable {
    public var received: Int
    public var lost: Int
    public var lateFrames: Int
    public var jitterMs: Int
    public var decodeMs: Int

    public init(received: Int, lost: Int, lateFrames: Int, jitterMs: Int, decodeMs: Int) {
        self.received = received
        self.lost = lost
        self.lateFrames = lateFrames
        self.jitterMs = jitterMs
        self.decodeMs = decodeMs
    }
}

/// `STREAM_RECONFIGURE`'s payload has the same shape as `STREAM_START.video`.
public typealias StreamReconfigurePayload = VideoConfig

public struct PingPayload: Codable, Sendable, Equatable {
    public var t: Int

    public init(t: Int) {
        self.t = t
    }
}

public struct PongPayload: Codable, Sendable, Equatable {
    public var t: Int

    public init(t: Int) {
        self.t = t
    }
}

public enum ByeReason: String, Codable, Sendable, Equatable {
    case user
    case protocolError = "protocol_error"
    case timeout
    case versionMismatch = "version_mismatch"
    case pairingFailed = "pairing_failed"
    case busy
}

public struct ByePayload: Codable, Sendable, Equatable {
    public var reason: ByeReason

    public init(reason: ByeReason) {
        self.reason = reason
    }
}

// MARK: - ControlMessage

/// The wire type code and name for each control message, `docs/protocol.md`
/// §2.2.
public enum ControlMessageType: UInt8, Sendable, Equatable, CaseIterable {
    case hello = 0x01
    case helloAck = 0x02
    case pairConfirm = 0x03
    case pairResult = 0x04
    case streamStart = 0x10
    case streamStarted = 0x11
    case streamStop = 0x12
    case keyframeRequest = 0x20
    case receiverReport = 0x21
    case streamReconfigure = 0x22
    case ping = 0x30
    case pong = 0x31
    case bye = 0x7F

    var wireName: String {
        switch self {
        case .hello: return "HELLO"
        case .helloAck: return "HELLO_ACK"
        case .pairConfirm: return "PAIR_CONFIRM"
        case .pairResult: return "PAIR_RESULT"
        case .streamStart: return "STREAM_START"
        case .streamStarted: return "STREAM_STARTED"
        case .streamStop: return "STREAM_STOP"
        case .keyframeRequest: return "KEYFRAME_REQUEST"
        case .receiverReport: return "RECEIVER_REPORT"
        case .streamReconfigure: return "STREAM_RECONFIGURE"
        case .ping: return "PING"
        case .pong: return "PONG"
        case .bye: return "BYE"
        }
    }
}

/// A control-channel message, `docs/protocol.md` §2.2. `unknown` carries
/// forward-compatible messages whose type this build does not recognise,
/// keeping the raw JSON payload so it can still be inspected or relayed.
public enum ControlMessage: Sendable, Equatable {
    case hello(HelloPayload)
    case helloAck(HelloAckPayload)
    case pairConfirm(PairConfirmPayload)
    case pairResult(PairResultPayload)
    case streamStart(StreamStartPayload)
    case streamStarted(StreamStartedPayload)
    case streamStop(EmptyPayload)
    case keyframeRequest(EmptyPayload)
    case receiverReport(ReceiverReportPayload)
    case streamReconfigure(StreamReconfigurePayload)
    case ping(PingPayload)
    case pong(PongPayload)
    case bye(ByePayload)
    case unknown(type: UInt8, payload: Data)

    /// The type this message decodes to/encodes from, or `nil` for
    /// `.unknown` (which carries its own raw type byte).
    private var knownType: ControlMessageType? {
        switch self {
        case .hello: return .hello
        case .helloAck: return .helloAck
        case .pairConfirm: return .pairConfirm
        case .pairResult: return .pairResult
        case .streamStart: return .streamStart
        case .streamStarted: return .streamStarted
        case .streamStop: return .streamStop
        case .keyframeRequest: return .keyframeRequest
        case .receiverReport: return .receiverReport
        case .streamReconfigure: return .streamReconfigure
        case .ping: return .ping
        case .pong: return .pong
        case .bye: return .bye
        case .unknown: return nil
        }
    }

    public var typeCode: UInt8 {
        if let knownType { return knownType.rawValue }
        guard case .unknown(let type, _) = self else { return 0 }
        return type
    }

    public var wireName: String {
        knownType?.wireName ?? "UNKNOWN"
    }
}
