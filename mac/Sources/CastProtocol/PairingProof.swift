import CryptoKit
import Foundation

/// PIN pairing proof, docs/protocol.md §2.4:
/// `base64(HMAC-SHA256(key: UTF8(pin), message: nonce || UTF8(senderDeviceId)))`.
public enum PairingProof {
    public static func make(pin: String, nonce: Data, senderDeviceId: String) -> String {
        Data(mac(pin: pin, nonce: nonce, senderDeviceId: senderDeviceId)).base64EncodedString()
    }

    /// Constant-time comparison of the decoded bytes (CryptoKit).
    public static func verify(_ candidate: String, pin: String, nonce: Data, senderDeviceId: String) -> Bool {
        guard let candidateBytes = Data(base64Encoded: candidate) else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            candidateBytes,
            authenticating: message(nonce: nonce, senderDeviceId: senderDeviceId),
            using: key(pin)
        )
    }

    private static func mac(pin: String, nonce: Data, senderDeviceId: String) -> HMAC<SHA256>.MAC {
        HMAC<SHA256>.authenticationCode(
            for: message(nonce: nonce, senderDeviceId: senderDeviceId),
            using: key(pin)
        )
    }

    private static func key(_ pin: String) -> SymmetricKey {
        SymmetricKey(data: Data(pin.utf8))
    }

    private static func message(nonce: Data, senderDeviceId: String) -> Data {
        nonce + Data(senderDeviceId.utf8)
    }
}
