import Foundation

/// One open control connection, already translated to the session's vocabulary. The adapter
/// owns the wire format; it never decides anything.
public protocol ControlConnection: Sendable {
    /// What the connection reports, in order; the stream ends when the connection is gone.
    func events() -> AsyncStream<SenderEvent>
    /// Sends the frame `effect` stands for; effects that are not frames are ignored.
    func send(_ effect: SenderEffect) async throws
    /// The address the connection reached, once it is established; nil before that. It is what a
    /// Bonjour service name resolved to, and where the media stream must go.
    func resolvedPeer() -> PeerAddress?
    func close()
}

/// Opens control connections. Opening never blocks: success or failure arrives as an event.
public protocol ControlConnector: Sendable {
    func open(_ endpoint: Endpoint) -> any ControlConnection
}

/// The write side of the trust store (the read side is `TrustStore`).
public protocol TrustSaver: Sendable {
    func save(pairingToken: String, forReceiver receiverId: String) throws
}
