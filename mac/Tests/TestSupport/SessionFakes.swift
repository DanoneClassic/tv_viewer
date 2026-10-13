import CastDomain
import Foundation

/// A monotonic clock the test moves by hand, so timeouts and the heartbeat are deterministic.
public final class FakeClock: MonotonicClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Int64

    public init(startMs: Int64 = 0) {
        current = startMs
    }

    public func nowMs() -> Int64 {
        lock.withLock { current }
    }

    public func advance(byMs delta: Int64) {
        lock.withLock { current += delta }
    }

    public func set(ms: Int64) {
        lock.withLock { current = ms }
    }
}

/// An in-memory `TrustStore` keyed by receiver id.
public final class InMemoryTrustStore: TrustStore, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String]

    public init(tokens: [String: String] = [:]) {
        self.tokens = tokens
    }

    public func pairingToken(forReceiver receiverId: String) -> String? {
        lock.withLock { tokens[receiverId] }
    }

    public func save(token: String, forReceiver receiverId: String) {
        lock.withLock { tokens[receiverId] = token }
    }

    /// The user removed the pairing (e.g. in Keychain Access).
    public func remove(forReceiver receiverId: String) {
        _ = lock.withLock { tokens.removeValue(forKey: receiverId) }
    }
}

/// A deterministic stand-in for the HMAC proof (docs/protocol.md §2.4). The real signer lives
/// in CastInfrastructure on top of CastProtocol.PairingProof, which the domain may not import.
public struct FakePairingProofSigner: PairingProofSigner {
    public init() {}

    public func proof(pin: String, nonce: Data, senderDeviceId: String) -> String {
        "proof(\(pin)|\(nonce.base64EncodedString())|\(senderDeviceId))"
    }
}
