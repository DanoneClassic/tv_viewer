import CastDomain
import CastProtocol
import Foundation

/// The real `PairingProofSigner`: the domain port over CastProtocol's HMAC (docs/protocol.md §2.4).
public struct HMACPairingProofSigner: PairingProofSigner {
    public init() {}

    public func proof(pin: String, nonce: Data, senderDeviceId: String) -> String {
        PairingProof.make(pin: pin, nonce: nonce, senderDeviceId: senderDeviceId)
    }
}
