import Foundation

/// Who this Mac is in every HELLO (docs/protocol.md §2.2), including the one protocol version it
/// speaks. The composition root builds it once from CastProtocol's version constant.
public struct SenderIdentity: Sendable, Equatable {
    public let protocolVersion: Int
    public let deviceId: String
    public let deviceName: String

    public init(protocolVersion: Int, deviceId: String, deviceName: String) {
        self.protocolVersion = protocolVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
    }
}

/// The domain's view of a HELLO to send.
public struct HelloRequest: Sendable, Equatable {
    public let protocolVersion: Int
    public let deviceId: String
    public let deviceName: String
    public let pairingToken: String?

    public init(protocolVersion: Int, deviceId: String, deviceName: String, pairingToken: String?) {
        self.protocolVersion = protocolVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.pairingToken = pairingToken
    }
}

/// HELLO_ACK status values (docs/protocol.md §2.2).
public enum HelloAckStatus: Sendable, Equatable {
    case ok
    case pairingRequired
    case versionMismatch
}

/// The TV's output mode, as announced in HELLO_ACK `display`.
public struct DisplayMode: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let refreshHz: Int

    public init(width: Int, height: Int, refreshHz: Int) {
        self.width = width
        self.height = height
        self.refreshHz = refreshHz
    }
}

/// What the receiver announced about itself in HELLO_ACK.
public struct ReceiverInfo: Sendable, Equatable {
    public let deviceId: String
    public let deviceName: String
    public let display: DisplayMode
    public let videoCodecs: [String]
    public let audioCodecs: [String]

    public init(deviceId: String, deviceName: String, display: DisplayMode, videoCodecs: [String], audioCodecs: [String]) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.display = display
        self.videoCodecs = videoCodecs
        self.audioCodecs = audioCodecs
    }
}

/// A received HELLO_ACK. `nonce` holds the decoded bytes; the adapter reports a nonce that is not
/// valid base64 as a protocol error.
public struct HelloAck: Sendable, Equatable {
    public let status: HelloAckStatus
    public let receiver: ReceiverInfo
    public let nonce: Data?

    public init(status: HelloAckStatus, receiver: ReceiverInfo, nonce: Data?) {
        self.status = status
        self.receiver = receiver
        self.nonce = nonce
    }
}

/// A received PAIR_RESULT.
public struct PairResult: Sendable, Equatable {
    public let ok: Bool
    public let pairingToken: String?
    public let attemptsLeft: Int

    public init(ok: Bool, pairingToken: String?, attemptsLeft: Int) {
        self.ok = ok
        self.pairingToken = pairingToken
        self.attemptsLeft = attemptsLeft
    }
}

/// The domain's view of STREAM_START (docs/protocol.md §2.2); CastProtocol maps it to the wire.
public struct StreamConfig: Sendable, Equatable {
    public let video: VideoConfig
    public let audio: AudioConfig?

    public init(video: VideoConfig, audio: AudioConfig?) {
        self.video = video
        self.audio = audio
    }
}

public struct VideoConfig: Sendable, Equatable {
    public let codec: String
    public let width: Int
    public let height: Int
    public let fps: Int
    public let bitrate: Int

    public init(codec: String, width: Int, height: Int, fps: Int, bitrate: Int) {
        self.codec = codec
        self.width = width
        self.height = height
        self.fps = fps
        self.bitrate = bitrate
    }
}

public struct AudioConfig: Sendable, Equatable {
    public let codec: String
    public let sampleRate: Int
    public let channels: Int

    public init(codec: String, sampleRate: Int, channels: Int) {
        self.codec = codec
        self.sampleRate = sampleRate
        self.channels = channels
    }
}

/// A received RECEIVER_REPORT (counts since the previous report).
public struct ReceiverReport: Sendable, Equatable {
    public let received: Int
    public let lost: Int
    public let lateFrames: Int
    public let jitterMs: Int
    public let decodeMs: Int

    public init(received: Int, lost: Int, lateFrames: Int, jitterMs: Int, decodeMs: Int) {
        self.received = received
        self.lost = lost
        self.lateFrames = lateFrames
        self.jitterMs = jitterMs
        self.decodeMs = decodeMs
    }
}

/// BYE reasons (docs/protocol.md §2.2).
public enum ByeReason: Sendable, Equatable {
    case user
    case protocolError
    case timeout
    case versionMismatch
    case pairingFailed
    case busy
}

/// Why a session ended in `failed`, shown to the user.
public enum SessionFailure: Sendable, Equatable {
    /// The TCP connection could not be opened or broke.
    case connection
    case timeout
    case versionMismatch
    case pairingFailed
    case protocolError
    case busy
    /// Capture, encoding or the UDP sender failed on this Mac.
    case mirroring

    /// The failure a BYE from the receiver stands for; nil for `user`, which is a normal end.
    init?(bye reason: ByeReason) {
        switch reason {
        case .user: return nil
        case .protocolError: self = .protocolError
        case .timeout: self = .timeout
        case .versionMismatch: self = .versionMismatch
        case .pairingFailed: self = .pairingFailed
        case .busy: self = .busy
        }
    }
}
