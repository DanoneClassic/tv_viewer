import Foundation

/// Monotonic time in milliseconds. The domain never reads a real clock; the app injects one.
public protocol MonotonicClock: Sendable {
    func nowMs() -> Int64
}

/// The sender's side of docs/protocol.md §2.4: the pairing token each receiver issued to this Mac.
/// Only reads go through the port; a new token is saved via `SenderEffect.storeTrust`.
public protocol TrustStore: Sendable {
    func pairingToken(forReceiver receiverId: String) -> String?
}

/// Computes the PAIR_CONFIRM proof (docs/protocol.md §2.4). The domain may not import CastProtocol
/// or CryptoKit, so the HMAC lives behind this port.
public protocol PairingProofSigner: Sendable {
    func proof(pin: String, nonce: Data, senderDeviceId: String) -> String
}
