import CastDomain
import CastProtocol
import Foundation

/// Translates between the control channel (CastProtocol messages) and SenderSession (domain
/// events and effects). Translation only: every decision stays in the session.
public enum SenderWireMapping {
    public static func event(for channelEvent: ControlChannelEvent) -> SenderEvent {
        switch channelEvent {
        case .connected: return .connectionEstablished
        case .connectFailed: return .connectionFailed
        case .received(let message): return event(for: message)
        case .malformed: return .protocolErrorReceived
        case .disconnected: return .disconnected
        }
    }

    /// The frame to send for `effect`, or nil for effects that are not control frames.
    public static func message(for effect: SenderEffect) -> ControlMessage? {
        switch effect {
        case .sendHello(let hello): return .hello(payload(hello))
        case .sendPairConfirm(let proof): return .pairConfirm(PairConfirmPayload(proof: proof))
        case .sendStreamStart(let start): return .streamStart(payload(start))
        case .sendStreamReconfigure(let video): return .streamReconfigure(payload(video))
        case .sendStreamStop: return .streamStop(EmptyPayload())
        case .sendBye(let reason): return .bye(ByePayload(reason: wire(reason)))
        case .sendPing(let t): return .ping(PingPayload(t: Int(t)))
        case .sendPong(let t): return .pong(PongPayload(t: Int(t)))
        default: return nil
        }
    }

    private static func event(for message: ControlMessage) -> SenderEvent {
        switch message {
        case .helloAck(let ack): return helloAck(ack)
        case .pairResult(let result): return .pairResultReceived(domain(result))
        case .bye(let bye): return .byeReceived(domain(bye.reason))
        case .ping(let ping): return .pingReceived(t: Int64(ping.t))
        case .pong(let pong): return .pongReceived(t: Int64(pong.t))
        case .unknown: return .unknownMessageReceived
        default: return streamEvent(for: message)
        }
    }

    private static func streamEvent(for message: ControlMessage) -> SenderEvent {
        switch message {
        case .streamStarted(let started): return .streamStartedReceived(mediaPort: started.mediaPort)
        case .streamStop: return .streamStopReceived
        case .keyframeRequest: return .keyframeRequestReceived
        case .receiverReport(let report): return .receiverReportReceived(domain(report))
        default: return .frameReceived
        }
    }

    /// A nonce that is not base64 is a malformed frame (see `HelloAck.nonce`).
    private static func helloAck(_ ack: HelloAckPayload) -> SenderEvent {
        let nonce = ack.nonce.map { Data(base64Encoded: $0) }
        if case .some(.none) = nonce { return .protocolErrorReceived }
        let receiver = ReceiverInfo(
            deviceId: ack.deviceId,
            deviceName: ack.deviceName,
            display: DisplayMode(width: ack.display.width, height: ack.display.height, refreshHz: ack.display.refreshHz),
            videoCodecs: ack.videoCodecs,
            audioCodecs: ack.audioCodecs
        )
        return .helloAckReceived(HelloAck(status: domain(ack.status), receiver: receiver, nonce: nonce ?? nil))
    }

    private static func domain(_ status: CastProtocol.HelloAckStatus) -> CastDomain.HelloAckStatus {
        switch status {
        case .ok: return .ok
        case .pairingRequired: return .pairingRequired
        case .versionMismatch: return .versionMismatch
        }
    }

    private static func domain(_ result: PairResultPayload) -> PairResult {
        PairResult(ok: result.ok, pairingToken: result.pairingToken, attemptsLeft: result.attemptsLeft)
    }

    private static func domain(_ report: ReceiverReportPayload) -> ReceiverReport {
        ReceiverReport(
            received: report.received, lost: report.lost, lateFrames: report.lateFrames,
            jitterMs: report.jitterMs, decodeMs: report.decodeMs)
    }

    private static func domain(_ reason: CastProtocol.ByeReason) -> CastDomain.ByeReason {
        switch reason {
        case .user: return .user
        case .protocolError: return .protocolError
        case .timeout: return .timeout
        case .versionMismatch: return .versionMismatch
        case .pairingFailed: return .pairingFailed
        case .busy: return .busy
        }
    }

    private static func wire(_ reason: CastDomain.ByeReason) -> CastProtocol.ByeReason {
        switch reason {
        case .user: return .user
        case .protocolError: return .protocolError
        case .timeout: return .timeout
        case .versionMismatch: return .versionMismatch
        case .pairingFailed: return .pairingFailed
        case .busy: return .busy
        }
    }

    private static func payload(_ hello: HelloRequest) -> HelloPayload {
        HelloPayload(
            protocolVersion: hello.protocolVersion,
            deviceId: hello.deviceId,
            deviceName: hello.deviceName,
            pairingToken: hello.pairingToken,
            intent: wire(hello.intent)
        )
    }

    private static func wire(_ intent: CastDomain.HelloIntent) -> CastProtocol.HelloIntent {
        switch intent {
        case .user: return .user
        case .reconnect: return .reconnect
        }
    }

    private static func payload(_ start: StreamStart) -> StreamStartPayload {
        StreamStartPayload(video: payload(start.video), audio: start.audio.map(payload))
    }

    private static func payload(_ video: StreamConfig) -> VideoConfig {
        VideoConfig(
            codec: video.codec,
            width: video.resolution.width,
            height: video.resolution.height,
            fps: video.fps,
            bitrate: video.bitrate
        )
    }

    private static func payload(_ audio: CastDomain.AudioConfig) -> CastProtocol.AudioConfig {
        CastProtocol.AudioConfig(codec: audio.codec, sampleRate: audio.sampleRate, channels: audio.channels)
    }
}
