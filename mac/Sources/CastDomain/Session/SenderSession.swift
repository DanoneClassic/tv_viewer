import Foundation

/// The Mac's session state machine (docs/architecture.md "SenderSession (Mac)", docs/protocol.md
/// §2.3–2.4). The caller feeds every control-channel, UI and timer event into `handle` and runs the
/// returned effects through its adapters in order. Every decision is made here; adapters only translate.
public struct SenderSession: Sendable {
    public private(set) var state: SenderState = .idle
    let identity: SenderIdentity
    let trustStore: any TrustStore
    private let proofSigner: any PairingProofSigner
    private let clock: any MonotonicClock
    let reconnectPolicy: ReconnectPolicy
    private var network = NetworkChangeDetector()

    public init(
        identity: SenderIdentity,
        trustStore: any TrustStore,
        proofSigner: any PairingProofSigner,
        clock: any MonotonicClock,
        reconnectPolicy: ReconnectPolicy = .standard
    ) {
        self.identity = identity
        self.trustStore = trustStore
        self.proofSigner = proofSigner
        self.clock = clock
        self.reconnectPolicy = reconnectPolicy
    }

    public mutating func handle(_ event: SenderEvent) -> [SenderEffect] {
        let now = clock.nowMs()
        return expanded(event, now).flatMap { step($0, now) }
    }

    private mutating func step(_ event: SenderEvent, _ now: Int64) -> [SenderEffect] {
        let current = event.isFromPeer ? state.heardFromPeer(at: now) : state
        let transition = dispatch(current, event, now)
        state = transition.state
        return event == .networkChanged ? transition.effects + [.restartDiscovery] : transition.effects
    }

    /// The path monitor's updates only feed the detector; a tick on which a new path settled is
    /// a network change first.
    private mutating func expanded(_ event: SenderEvent, _ now: Int64) -> [SenderEvent] {
        switch event {
        case .networkPathUpdated(let path):
            network.observe(path, at: now)
            return []
        case .tick:
            return network.settle(at: now) ? [.networkChanged, .tick] : [.tick]
        default:
            return [event]
        }
    }

    private func dispatch(_ current: SenderState, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch current {
        case .idle, .failed: return idle(current, event)
        case .connecting(let tv): return connecting(current, tv, event, now)
        case .handshaking(let tv, let helloSentAt): return handshaking(current, tv, helloSentAt, event, now)
        case .awaitingPin(let pending): return awaitingPin(current, pending, event)
        case .pairing(let pending): return pairing(current, pending, event, now)
        case .ready(let link): return ready(current, link, event, now)
        case .streaming(let link, let config): return streaming(current, link, config, event, now)
        case .reconnecting(let retry): return reconnecting(current, retry, event, now)
        }
    }

    private func idle(_ current: SenderState, _ event: SenderEvent) -> Transition {
        switch event {
        case .connectRequested(let tv):
            return Transition(.connecting(tv), [.openConnection(tv.endpoint)])
        case .stopRequested:
            // Dismisses a failure.
            return Transition(.idle)
        default:
            return Transition(current)
        }
    }

    private func connecting(_ current: SenderState, _ tv: TVDevice, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch event {
        case .connectionEstablished:
            return Transition(.handshaking(tv, helloSentAt: now), [.sendHello(hello(for: tv))])
        case .connectionFailed:
            return failed(.connection)
        case .stopRequested, .systemWillSleep:
            return Transition(.idle, [.closeConnection])
        default:
            return Transition(current)
        }
    }

    func hello(for tv: TVDevice, intent: HelloIntent = .user) -> HelloRequest {
        HelloRequest(
            protocolVersion: identity.protocolVersion,
            deviceId: identity.deviceId,
            deviceName: identity.deviceName,
            pairingToken: trustStore.pairingToken(forReceiver: tv.id),
            intent: intent
        )
    }

    private func handshaking(
        _ current: SenderState,
        _ tv: TVDevice,
        _ helloSentAt: Int64,
        _ event: SenderEvent,
        _ now: Int64
    ) -> Transition {
        switch event {
        case .helloAckReceived(let ack):
            return helloAck(current, ack, tv, now)
        case .byeReceived(.user):
            return failed(.tvAppNotOpen, [.closeConnection])
        case .tick:
            return failIfOverdue(current, since: helloSentAt, limitMs: Self.handshakeTimeoutMs, now)
        default:
            return duringHandshake(current, event)
        }
    }

    private func helloAck(_ current: SenderState, _ ack: HelloAck, _ tv: TVDevice, _ now: Int64) -> Transition {
        switch ack.status {
        case .ok:
            return Transition(.ready(LiveLink(tv: tv, receiver: ack.receiver, openedAt: now)))
        case .pairingRequired:
            guard let nonce = ack.nonce else { return protocolError(current) }
            let pending = PendingPairing(tv: tv, receiver: ack.receiver, flow: PairingFlow(nonce: nonce))
            return Transition(.awaitingPin(pending), [.showPinPrompt(attemptsLeft: pending.attemptsLeft)])
        case .versionMismatch:
            return versionMismatch()
        }
    }

    private func awaitingPin(_ current: SenderState, _ pending: PendingPairing, _ event: SenderEvent) -> Transition {
        guard case .pinSubmitted(let pin) = event else { return duringHandshake(current, event) }
        guard let proof = pending.flow.proof(pin: pin, senderDeviceId: identity.deviceId, signer: proofSigner) else {
            return Transition(current, [.rejectMalformedPin])
        }
        return Transition(.pairing(pending), [.sendPairConfirm(proof: proof)])
    }

    private func pairing(_ current: SenderState, _ pending: PendingPairing, _ event: SenderEvent, _ now: Int64) -> Transition {
        guard case .pairResultReceived(let result) = event else { return duringHandshake(current, event) }
        var flow = pending.flow
        switch flow.apply(result) {
        case .paired(let token):
            return Transition(
                .ready(LiveLink(tv: pending.tv, receiver: pending.receiver, openedAt: now)),
                [.hidePinPrompt] + storeTrust(token, for: pending)
            )
        case .retry(let attemptsLeft):
            return Transition(.awaitingPin(pending.with(flow)), [.showPinPrompt(attemptsLeft: attemptsLeft)])
        case .failed:
            return failed(.pairingFailed, [.hidePinPrompt, .closeConnection])
        case .malformed:
            return protocolError(current)
        }
    }

    /// The token is the receiver's (docs/protocol.md §2.4), but the next HELLO looks it up by the
    /// local TV id, which differs for a TV entered by hand (`manual:host:port`).
    private func storeTrust(_ token: String, for pending: PendingPairing) -> [SenderEffect] {
        let ids = [pending.receiver.deviceId, pending.tv.id]
        let uniqueIds = ids[0] == ids[1] ? [ids[0]] : ids
        return uniqueIds.map { .storeTrust(receiverId: $0, pairingToken: token) }
    }

    private func ready(_ current: SenderState, _ link: LiveLink, _ event: SenderEvent, _ now: Int64) -> Transition {
        switch event {
        case .startRequested(let config):
            return Transition(.streaming(link, config), [.sendStreamStart(config)])
        default:
            return live(current, link, event, now) { .ready($0) }
        }
    }

    private func streaming(
        _ current: SenderState,
        _ link: LiveLink,
        _ config: StreamStart,
        _ event: SenderEvent,
        _ now: Int64
    ) -> Transition {
        switch event {
        case .streamStartedReceived(let mediaPort):
            return Transition(current, [.startMirroring(config, mediaPort: mediaPort)])
        case .streamStopReceived:
            return Transition(.ready(link), [.stopMirroring])
        case .restartStreamRequested, .pixelRateStepRequested:
            return Transition(.ready(link), [.stopMirroring, .sendStreamStop])
        case .keyframeRequestReceived:
            return Transition(current, [.forceKeyframe])
        case .audioFailed:
            return Transition(current, [.reportAudioFailure])
        case .receiverReportReceived(let report):
            return Transition(current, [.applyReceiverReport(report)])
        case .reconfigureRequested(let video):
            return Transition(.streaming(link, StreamStart(video: video, audio: config.audio, fit: config.fit)), [.sendStreamReconfigure(video)])
        default:
            return live(current, link, event, now) { .streaming($0, config) }
        }
    }

    /// Events a handshaken link (ready or streaming) handles the same way; `rebuild` puts an
    /// updated link back into the current state.
    private func live(
        _ current: SenderState,
        _ link: LiveLink,
        _ event: SenderEvent,
        _ now: Int64,
        rebuild: (LiveLink) -> SenderState
    ) -> Transition {
        switch event {
        case .pingReceived(let t):
            return Transition(current, [.sendPong(t: t)])
        case .pongReceived(let t):
            return pong(current, link, sentAt: t, now, rebuild)
        case .tick:
            return keepalive(current, link, now, rebuild)
        case .disconnected:
            return lost(current, link, .connectionDropped, current.teardown, fallback: .connection, now)
        case .byeReceived(let reason):
            return lost(current, link, .bye(reason), current.teardown + [.closeConnection], fallback: SessionFailure(bye: reason), now)
        case .systemWillSleep:
            return sleeping(current, link)
        case .networkChanged:
            return lost(current, link, .networkChanged, current.teardown + [.sendBye(.user), .closeConnection], fallback: .connection, now)
        case .mirroringFailed:
            // The protocol has no "internal error" BYE reason; protocol_error is the closest one.
            return failed(.mirroring, current.teardown + [.sendBye(.protocolError), .closeConnection])
        default:
            return anyConnected(current, event)
        }
    }

    /// docs/protocol.md §2.2: unknown message types are ignored, except inside the handshake.
    private func duringHandshake(_ current: SenderState, _ event: SenderEvent) -> Transition {
        guard event == .unknownMessageReceived else { return anyConnected(current, event) }
        return protocolError(current)
    }

    /// Events every state with an open control connection handles the same way.
    private func anyConnected(_ current: SenderState, _ event: SenderEvent) -> Transition {
        switch event {
        case .stopRequested, .systemWillSleep:
            return Transition(.idle, current.teardown + [.sendBye(.user), .closeConnection])
        case .byeReceived(let reason):
            return bye(current, reason)
        case .disconnected:
            return failed(.connection, current.teardown)
        case .protocolErrorReceived:
            return protocolError(current)
        default:
            return Transition(current)
        }
    }

    /// docs/protocol.md §2.3: a receiver of another protocol version is told so and left.
    func versionMismatch() -> Transition {
        failed(.versionMismatch, [.sendBye(.versionMismatch), .closeConnection])
    }

    /// docs/protocol.md §2.1: undo what the state started, tell the receiver BYE protocol_error, close.
    func protocolError(_ current: SenderState) -> Transition {
        failed(.protocolError, current.teardown + [.sendBye(.protocolError), .closeConnection])
    }

    /// BYE `user` is a normal end; any other reason is an error the user sees.
    private func bye(_ current: SenderState, _ reason: ByeReason) -> Transition {
        ended(SessionFailure(bye: reason), current.teardown + [.closeConnection])
    }

    /// A live link ended by `loss`, after `closing`: a trusted TV is tried again, otherwise the
    /// session ends as `fallback` says (nil: idle).
    private func lost(
        _ current: SenderState,
        _ link: LiveLink,
        _ loss: LinkLoss,
        _ closing: [SenderEffect],
        fallback: SessionFailure?,
        _ now: Int64
    ) -> Transition {
        guard ReconnectPolicy.retries(after: loss), isTrusted(link.tv),
              let retry = Reconnection(
                tv: link.tv, wasStreaming: current.isStreaming, outcome: fallback, lostAt: now, policy: reconnectPolicy)
        else { return ended(fallback, closing) }
        return Transition(.reconnecting(retry), closing)
    }

    /// The TV is told at once instead of waiting for the heartbeat; a stream to a trusted TV
    /// comes back after the wake.
    private func sleeping(_ current: SenderState, _ link: LiveLink) -> Transition {
        let closing = current.teardown + [.sendBye(.user), .closeConnection]
        guard current.isStreaming, isTrusted(link.tv) else { return Transition(.idle, closing) }
        return Transition(.reconnecting(Reconnection(asleepWith: link.tv)), closing)
    }

    /// Only a TV that issued this Mac a token is retried: a retry never asks for a PIN.
    func isTrusted(_ tv: TVDevice) -> Bool {
        trustStore.pairingToken(forReceiver: tv.id) != nil
    }

    /// The end of a session: idle without a failure, otherwise failed and reported.
    func ended(_ failure: SessionFailure?, _ effects: [SenderEffect]) -> Transition {
        guard let failure else { return Transition(.idle, effects) }
        return failed(failure, effects)
    }

    /// docs/protocol.md §4.10: a usable PONG updates the smoothed round trip and reports it.
    private func pong(
        _ current: SenderState,
        _ link: LiveLink,
        sentAt: Int64,
        _ now: Int64,
        _ rebuild: (LiveLink) -> SenderState
    ) -> Transition {
        let updated = link.ponged(sentAt: sentAt, now: now)
        guard updated != link, let rounded = updated.roundTrip.roundedMs else { return Transition(current) }
        return Transition(rebuild(updated), [.reportRoundTrip(milliseconds: rounded)])
    }

    /// Drop a silent receiver, otherwise PING once a second.
    private func keepalive(
        _ current: SenderState,
        _ link: LiveLink,
        _ now: Int64,
        _ rebuild: (LiveLink) -> SenderState
    ) -> Transition {
        if isOverdue(since: link.lastFrameAt, limitMs: Self.heartbeatTimeoutMs, now) {
            return lost(current, link, .heartbeatTimeout, current.teardown + [.closeConnection], fallback: .timeout, now)
        }
        guard now - link.lastPingSentAt >= Self.pingIntervalMs else { return Transition(current) }
        return Transition(rebuild(link.pinged(at: now)), [.sendPing(t: now)])
    }

    private func failIfOverdue(_ current: SenderState, since: Int64, limitMs: Int64, _ now: Int64) -> Transition {
        isOverdue(since: since, limitMs: limitMs, now) ? timedOut(current) : Transition(current)
    }

    /// Exactly at the limit is still in time (sender_session.feature boundary rows).
    func isOverdue(since: Int64, limitMs: Int64, _ now: Int64) -> Bool {
        now - since > limitMs
    }

    /// The peer is considered gone: undo what the state started and close, without a BYE.
    private func timedOut(_ current: SenderState) -> Transition {
        failed(.timeout, current.teardown + [.closeConnection])
    }

    /// Every way into `failed` also tells the user why.
    func failed(_ failure: SessionFailure, _ effects: [SenderEffect] = []) -> Transition {
        Transition(.failed(failure), effects + [.reportFailure(failure)])
    }

    /// docs/protocol.md §2.3 "Handshake timeout": at most 5 s for HELLO_ACK.
    static let handshakeTimeoutMs: Int64 = 5_000

    /// docs/protocol.md §2.3 "Keepalive": no frame of any type for 3 s.
    private static let heartbeatTimeoutMs: Int64 = 3_000

    /// docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s.
    private static let pingIntervalMs: Int64 = 1_000
}

/// The next state and the effects that get there.
struct Transition {
    let state: SenderState
    let effects: [SenderEffect]

    init(_ state: SenderState, _ effects: [SenderEffect] = []) {
        self.state = state
        self.effects = effects
    }
}
