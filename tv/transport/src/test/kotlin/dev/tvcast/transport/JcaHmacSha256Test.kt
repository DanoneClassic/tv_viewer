package dev.tvcast.transport

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.transport.support.vectorCases
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Named
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.util.HexFormat

/** The production HMAC adapter must reproduce specs/vectors/pairing_proof.json (docs/protocol.md §2.4). */
class JcaHmacSha256Test {

    @ParameterizedTest(name = "{0}")
    @MethodSource("positiveCases")
    fun `pairing proof built on the adapter matches the golden vector`(case: ProofCase) {
        val verifier = PairingVerifier(JcaHmacSha256())

        assertThat(verifier.proofFor(case.pin, Nonce(case.nonce), case.senderId)).isEqualTo(case.proof)
    }

    @Test
    fun `mac is HMAC-SHA256 as in RFC 4231 test case 2`() {
        val mac = JcaHmacSha256().mac("Jefe".encodeToByteArray(), "what do ya want for nothing?".encodeToByteArray())

        assertThat(HexFormat.of().formatHex(mac))
            .isEqualTo("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    }

    data class ProofCase(val pin: String, val nonce: String, val senderId: String, val proof: String)

    companion object {
        @JvmStatic
        fun positiveCases(): List<Arguments> = vectorCases("pairing_proof.json")
            .filter { it.getValue("expected").jsonObject["proof_b64"] != null }
            .map { case ->
                val input = case.getValue("input").jsonObject
                Arguments.of(
                    Named.of(
                        case.getValue("name").jsonPrimitive.content,
                        ProofCase(
                            pin = input.getValue("pin").jsonPrimitive.content,
                            nonce = input.getValue("nonce_b64").jsonPrimitive.content,
                            senderId = input.getValue("sender_device_id").jsonPrimitive.content,
                            proof = case.getValue("expected").jsonObject.getValue("proof_b64").jsonPrimitive.content,
                        ),
                    ),
                )
            }
    }
}
