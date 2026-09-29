import Foundation

/// What a PAIR_RESULT means for the pairing in progress.
public enum PairingOutcome: Sendable, Equatable {
    case paired(pairingToken: String)
    /// Wrong PIN; the receiver allows `attemptsLeft` more tries for this nonce.
    case retry(attemptsLeft: Int)
    /// The last attempt was wrong; the receiver ends the session with BYE pairing_failed.
    case failed
    /// `ok` without a `pairingToken`: a missing required field (docs/protocol.md §2.1).
    case malformed
}

/// The sender's half of PIN pairing for one nonce (docs/protocol.md §2.4): checks the PIN the
/// user typed, signs it, and follows the receiver's attempt count.
public struct PairingFlow: Sendable, Equatable {
    /// docs/protocol.md §2.4: 3 attempts per nonce.
    public static let attemptsPerNonce = 3

    public let nonce: Data
    public private(set) var attemptsLeft = PairingFlow.attemptsPerNonce

    public init(nonce: Data) {
        self.nonce = nonce
    }

    /// The PAIR_CONFIRM proof for `pin`, or nil if `pin` is not exactly 4 ASCII digits.
    public func proof(pin: String, senderDeviceId: String, signer: any PairingProofSigner) -> String? {
        guard Self.isWellFormed(pin) else { return nil }
        return signer.proof(pin: pin, nonce: nonce, senderDeviceId: senderDeviceId)
    }

    /// The receiver counts the attempts, so its `attemptsLeft` is taken as is.
    public mutating func apply(_ result: PairResult) -> PairingOutcome {
        attemptsLeft = result.attemptsLeft
        if result.ok {
            return result.pairingToken.map { .paired(pairingToken: $0) } ?? .malformed
        }
        return attemptsLeft > 0 ? .retry(attemptsLeft: attemptsLeft) : .failed
    }

    private static func isWellFormed(_ pin: String) -> Bool {
        pin.utf8.count == 4 && pin.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }
}
