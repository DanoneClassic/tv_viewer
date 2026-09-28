import Foundation

/// Sender session states (docs/architecture.md "SenderSession (Mac)").
public enum SenderState: Sendable, Equatable {
    case idle
    case connecting(TVDevice)
    case handshaking(TVDevice)
    case awaitingPin(PendingPairing)
    case pairing(PendingPairing)
    case ready(LiveLink)
    case streaming(LiveLink, StreamConfig)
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

/// A handshaken control connection to `receiver`.
public struct LiveLink: Sendable, Equatable {
    public let tv: TVDevice
    public let receiver: ReceiverInfo
}

/// What the control channel, the UI or the timer reports to the session.
public enum SenderEvent: Sendable, Equatable {
    case connectRequested(TVDevice)
    case connectionEstablished
    case connectionFailed
    case helloAckReceived(HelloAck)
    case pinSubmitted(String)
    case pairResultReceived(PairResult)
    case startRequested(StreamConfig)
    case stopRequested
    case byeReceived(ByeReason)
}

/// What the session asks its adapters (control channel, UI, trust store, mirroring pipeline) to do.
public enum SenderEffect: Sendable, Equatable {
    case openConnection(Endpoint)
    case sendHello(HelloRequest)
    case showPinPrompt(attemptsLeft: Int)
    case hidePinPrompt
    case sendPairConfirm(proof: String)
    case storeTrust(receiverId: String, pairingToken: String)
    case sendStreamStart(StreamConfig)
    case stopMirroring
    case sendBye(ByeReason)
    case closeConnection
    case reportFailure(SessionFailure)
    case rejectMalformedPin
}
