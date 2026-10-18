import Foundation

/// Sender session states (docs/architecture.md "SenderSession (Mac)").
public enum SenderState: Sendable, Equatable {
    case idle
    case connecting(TVDevice)
    /// HELLO was sent at `helloSentAt`; waiting for HELLO_ACK.
    case handshaking(TVDevice, helloSentAt: Int64)
    case awaitingPin(PendingPairing)
    case pairing(PendingPairing)
    case ready(LiveLink)
    case streaming(LiveLink, StreamStart)
    /// A live session was lost; it is tried again with the trusted token.
    case reconnecting(Reconnection)
    case failed(SessionFailure)
}

/// A receiver that answered `pairing_required`: the PIN it shows is needed to go on.
public struct PendingPairing: Sendable, Equatable {
    public let tv: TVDevice
    public let receiver: ReceiverInfo
    public let flow: PairingFlow

    public var attemptsLeft: Int { flow.attemptsLeft }

    func with(_ flow: PairingFlow) -> PendingPairing {
        PendingPairing(tv: tv, receiver: receiver, flow: flow)
    }
}

extension SenderState {
    /// Effects that undo what this state started (PIN prompt, mirroring) when the session ends.
    var teardown: [SenderEffect] {
        switch self {
        case .awaitingPin, .pairing: return [.hidePinPrompt]
        case .streaming: return [.stopMirroring]
        default: return []
        }
    }

    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }

    /// This state after a frame from the receiver arrived at `now`; only live links track it.
    func heardFromPeer(at now: Int64) -> SenderState {
        switch self {
        case .ready(let link): return .ready(link.heard(at: now))
        case .streaming(let link, let config): return .streaming(link.heard(at: now), config)
        default: return self
        }
    }
}

/// A handshaken control connection to `receiver`. `lastFrameAt` is when it was last heard from
/// (heartbeat), `lastPingSentAt` when this Mac last sent PING (keepalive).
public struct LiveLink: Sendable, Equatable {
    public let tv: TVDevice
    public let receiver: ReceiverInfo
    public let lastFrameAt: Int64
    public let lastPingSentAt: Int64
    /// Round trip to the receiver, measured from this Mac's PINGs (docs/protocol.md §4.10).
    public let roundTrip: RoundTripEstimator

    /// A fresh link: the heartbeat and the PING schedule both start `now`.
    init(tv: TVDevice, receiver: ReceiverInfo, openedAt now: Int64) {
        self.init(tv: tv, receiver: receiver, lastFrameAt: now, lastPingSentAt: now, roundTrip: RoundTripEstimator())
    }

    private init(tv: TVDevice, receiver: ReceiverInfo, lastFrameAt: Int64, lastPingSentAt: Int64, roundTrip: RoundTripEstimator) {
        self.tv = tv
        self.receiver = receiver
        self.lastFrameAt = lastFrameAt
        self.lastPingSentAt = lastPingSentAt
        self.roundTrip = roundTrip
    }

    func heard(at now: Int64) -> LiveLink {
        LiveLink(tv: tv, receiver: receiver, lastFrameAt: now, lastPingSentAt: lastPingSentAt, roundTrip: roundTrip)
    }

    func pinged(at now: Int64) -> LiveLink {
        LiveLink(tv: tv, receiver: receiver, lastFrameAt: lastFrameAt, lastPingSentAt: now, roundTrip: roundTrip)
    }

    /// The link after the PONG for the PING sent at `sentAt` arrived at `now`; unchanged if the PONG is not usable.
    func ponged(sentAt: Int64, now: Int64) -> LiveLink {
        var estimator = roundTrip
        estimator.record(sentAt: sentAt, now: now)
        return LiveLink(tv: tv, receiver: receiver, lastFrameAt: lastFrameAt, lastPingSentAt: lastPingSentAt, roundTrip: estimator)
    }
}

/// What the control channel, the UI or the timer reports to the session.
public enum SenderEvent: Sendable, Equatable {
    case connectRequested(TVDevice)
    case connectionEstablished
    case connectionFailed
    case helloAckReceived(HelloAck)
    case pinSubmitted(String)
    case pairResultReceived(PairResult)
    case startRequested(StreamStart)
    /// The user asks for a stream on a connected link. The session never sees it: `SessionDriver`
    /// plans the stream (`StreamAutoStart`) and submits `startRequested` in its place.
    case startMirroringRequested
    /// Settings that shape the stream changed while mirroring (they apply at once): stop the running
    /// stream and plan a new one on the same link. Outside a stream it does nothing.
    case restartStreamRequested
    /// The receiver cannot keep up with the stream's pixel rate (docs/protocol.md §5.1) and a lower
    /// rung was remembered for it: restart like `restartStreamRequested`. `SessionDriver` drops the
    /// request when there is no lower rung.
    case pixelRateStepRequested
    case stopRequested
    case byeReceived(ByeReason)
    /// The control connection was closed or broke without a BYE.
    case disconnected
    /// PING{t} from the receiver.
    case pingReceived(t: Int64)
    /// PONG{t}: the receiver's answer to this Mac's PING sent at `t`.
    case pongReceived(t: Int64)
    case keyframeRequestReceived
    case receiverReportReceived(ReceiverReport)
    /// STREAM_STARTED{mediaPort}: the UDP port the receiver listens on.
    case streamStartedReceived(mediaPort: Int)
    /// STREAM_STOP from the receiver.
    case streamStopReceived
    /// New video settings for the running stream (from the bitrate controller or the user).
    case reconfigureRequested(StreamConfig)
    /// The mirroring pipeline (capture, encoder, UDP sender) failed.
    case mirroringFailed
    /// The sound capture or its sender failed while the picture goes on.
    case audioFailed
    /// `SenderEffect.storeTrust` failed.
    case trustStoreFailed
    /// A malformed frame (docs/protocol.md §2.1: oversize, not JSON, missing required fields).
    case protocolErrorReceived
    /// A frame of a type this sender does not know (docs/protocol.md §2.2).
    case unknownMessageReceived
    /// Any other control frame (e.g. PONG); it only proves the receiver is alive.
    case frameReceived
    /// Periodic timer; the session reads the time from its clock.
    case tick
    /// The Mac is about to sleep.
    case systemWillSleep
    /// The Mac woke from sleep.
    case systemDidWake
    /// What the network path monitor reports; the session tells real changes from noise.
    case networkPathUpdated(NetworkPath)
    /// The Mac's active network path changed (a new path settled).
    case networkChanged

    /// True for every control frame received from the receiver (heartbeat, docs/protocol.md §2.3).
    var isFromPeer: Bool {
        switch self {
        case .helloAckReceived, .pairResultReceived, .byeReceived, .pingReceived, .pongReceived,
             .keyframeRequestReceived, .receiverReportReceived, .frameReceived, .unknownMessageReceived,
             .streamStartedReceived, .streamStopReceived:
            return true
        default:
            return false
        }
    }
}

/// What the session asks its adapters (control channel, UI, trust store, mirroring pipeline) to do.
public enum SenderEffect: Sendable, Equatable {
    case openConnection(Endpoint)
    case sendHello(HelloRequest)
    case showPinPrompt(attemptsLeft: Int)
    case hidePinPrompt
    case sendPairConfirm(proof: String)
    case storeTrust(receiverId: String, pairingToken: String)
    case sendStreamStart(StreamStart)
    case stopMirroring
    case sendBye(ByeReason)
    case closeConnection
    case reportFailure(SessionFailure)
    case rejectMalformedPin
    case sendPing(t: Int64)
    case startMirroring(StreamStart, mediaPort: Int)
    case sendStreamReconfigure(StreamConfig)
    /// STREAM_STOP to the receiver: the stream ends, the session stays.
    case sendStreamStop
    case forceKeyframe
    case applyReceiverReport(ReceiverReport)
    case sendPong(t: Int64)
    /// The smoothed round trip to the receiver changed; the menu shows it while streaming.
    case reportRoundTrip(milliseconds: Int)
    /// Tell the user the stream has no sound any more; the picture is unaffected.
    case reportAudioFailure
    /// Browse for TVs again: after a network change they may have new addresses.
    case restartDiscovery
}
