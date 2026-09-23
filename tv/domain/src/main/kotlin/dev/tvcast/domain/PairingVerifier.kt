package dev.tvcast.domain

import java.util.Base64

/**
 * Port for HMAC-SHA256. The domain may not import javax.crypto, so the real
 * implementation lives in an adapter module and is injected by the app.
 */
interface HmacSha256 {
    fun mac(key: ByteArray, data: ByteArray): ByteArray
}

/**
 * Pairing proof, docs/protocol.md §2.4:
 * `proof = base64(HMAC-SHA256(key = UTF8(PIN), message = nonceBytes ‖ UTF8(senderDeviceId)))`.
 */
class PairingVerifier(private val hmac: HmacSha256) {

    fun proofFor(pin: String, nonce: Nonce, senderId: String): String =
        Base64.getEncoder().encodeToString(
            hmac.mac(pin.encodeToByteArray(), nonce.bytes() + senderId.encodeToByteArray()),
        )

    /**
     * Compares the canonical (padded base64) proof text in constant time, so a malformed
     * or non-canonical proof is simply unequal and never throws.
     */
    fun verify(pin: String, nonce: Nonce, senderId: String, proof: String): Boolean =
        constantTimeEquals(proofFor(pin, nonce, senderId).encodeToByteArray(), proof.encodeToByteArray())
}
