import Foundation

/// The Mac's session state machine (docs/architecture.md "SenderSession (Mac)", docs/protocol.md
/// §2.3–2.4). The caller feeds every control-channel, UI and timer event into `handle` and runs the
/// returned effects through its adapters in order. Every decision is made here; adapters only translate.
public struct SenderSession: Sendable {
    public private(set) var state: SenderState = .idle
    private let identity: SenderIdentity
    private let trustStore: any TrustStore
    private let proofSigner: any PairingProofSigner
    private let clock: any MonotonicClock

    public init(
        identity: SenderIdentity,
        trustStore: any TrustStore,
        proofSigner: any PairingProofSigner,
        clock: any MonotonicClock
    ) {
        self.identity = identity
        self.trustStore = trustStore
        self.proofSigner = proofSigner
        self.clock = clock
    }

    public mutating func handle(_ event: SenderEvent) -> [SenderEffect] {
        let transition = dispatch(event)
        state = transition.state
        return transition.effects
    }

    private func dispatch(_ event: SenderEvent) -> Transition {
        switch state {
        case .idle, .failed: return idle(event)
        case .connecting(let tv): return connecting(tv, event)
        case .handshaking(let tv): return handshaking(tv, event)
        case .awaitingPin(let pending): return awaitingPin(pending, event)
        case .pairing(let pending): return pairing(pending, event)
        case .ready(let link): return ready(link, event)
        case .streaming(let link, let config): return streaming(link, config, event)
        }
    }

    private func idle(_ event: SenderEvent) -> Transition {
        guard case .connectRequested(let tv) = event else { return Transition(state) }
        return Transition(.connecting(tv), [.openConnection(tv.endpoint)])
    }

    private func connecting(_ tv: TVDevice, _ event: SenderEvent) -> Transition {
        switch event {
        case .connectionEstablished:
            return Transition(.handshaking(tv), [.sendHello(hello(for: tv))])
        case .connectionFailed:
            return failed(.connection)
        default:
            return Transition(state)
        }
    }

    private func hello(for tv: TVDevice) -> HelloRequest {
        HelloRequest(
            protocolVersion: identity.protocolVersion,
            deviceId: identity.deviceId,
            deviceName: identity.deviceName,
            pairingToken: trustStore.pairingToken(forReceiver: tv.id)
        )
    }

    private func handshaking(_ tv: TVDevice, _ event: SenderEvent) -> Transition {
        guard case .helloAckReceived(let ack) = event else { return Transition(state) }
        switch ack.status {
        case .ok:
            return Transition(.ready(LiveLink(tv: tv, receiver: ack.receiver)))
        case .pairingRequired:
            let pending = PendingPairing(tv: tv, receiver: ack.receiver, flow: PairingFlow(nonce: ack.nonce ?? Data()))
            return Transition(.awaitingPin(pending), [.showPinPrompt(attemptsLeft: pending.attemptsLeft)])
        case .versionMismatch:
            return failed(.versionMismatch, [.sendBye(.versionMismatch), .closeConnection])
        }
    }

    private func awaitingPin(_ pending: PendingPairing, _ event: SenderEvent) -> Transition {
        guard case .pinSubmitted(let pin) = event else { return Transition(state) }
        guard let proof = pending.flow.proof(pin: pin, senderDeviceId: identity.deviceId, signer: proofSigner) else {
            return Transition(state, [.rejectMalformedPin])
        }
        return Transition(.pairing(pending), [.sendPairConfirm(proof: proof)])
    }

    private func pairing(_ pending: PendingPairing, _ event: SenderEvent) -> Transition {
        guard case .pairResultReceived(let result) = event else { return Transition(state) }
        var flow = pending.flow
        switch flow.apply(result) {
        case .paired(let token):
            return Transition(
                .ready(LiveLink(tv: pending.tv, receiver: pending.receiver)),
                [.hidePinPrompt, .storeTrust(receiverId: pending.receiver.deviceId, pairingToken: token)]
            )
        case .retry(let attemptsLeft):
            return Transition(.awaitingPin(pending.with(flow)), [.showPinPrompt(attemptsLeft: attemptsLeft)])
        case .failed:
            return failed(.pairingFailed, [.hidePinPrompt, .closeConnection])
        case .malformed:
            return Transition(state)
        }
    }

    private func ready(_ link: LiveLink, _ event: SenderEvent) -> Transition {
        guard case .startRequested(let config) = event else { return Transition(state) }
        return Transition(.streaming(link, config), [.sendStreamStart(config)])
    }

    private func streaming(_ link: LiveLink, _ config: StreamConfig, _ event: SenderEvent) -> Transition {
        switch event {
        case .stopRequested:
            return Transition(.idle, [.stopMirroring, .sendBye(.user), .closeConnection])
        case .byeReceived(.user):
            return Transition(.idle, [.stopMirroring, .closeConnection])
        case .byeReceived:
            return failed(.protocolError, [.stopMirroring, .closeConnection])
        default:
            return Transition(state)
        }
    }

    /// Every way into `failed` also tells the user why.
    private func failed(_ failure: SessionFailure, _ effects: [SenderEffect] = []) -> Transition {
        Transition(.failed(failure), effects + [.reportFailure(failure)])
    }
}

/// The next state and the effects that get there.
private struct Transition {
    let state: SenderState
    let effects: [SenderEffect]

    init(_ state: SenderState, _ effects: [SenderEffect] = []) {
        self.state = state
        self.effects = effects
    }
}
