package dev.tvcast.domain

import dev.tvcast.domain.support.JcaHmacSha256
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

class PairingVerifierTest {

    private val verifier = PairingVerifier(JcaHmacSha256())
    private val nonce = Nonce("AAECAwQFBgcICQoLDA0ODw==")
    private val correct = "TmysaUr25QAgFV0x1CpC/o7R1OI2xXwwbvlvO1V1SI8=" // pin 0000, mac-device-0001

    @ParameterizedTest
    @ValueSource(
        strings = [
            "",
            "not base64 at all!",
            "TmysaUr25QAgFV0x1CpC/o7R1OI2xXwwbvlvO1V1SI8", // §2.4 requires standard padded base64
            "TmysaUr25QAgFV0x1CpC/o7R1OI2xXwwbvlvO1V1", // truncated proof
            "TmysaUr25QAgFV0x1CpC/o7R1OI2xXwwbvlvO1V1SI8AAAA", // correct proof with trailing bytes
        ],
    )
    fun `malformed or truncated proofs are rejected without throwing`(proof: String) {
        val accepted = verifier.verify("0000", nonce, "mac-device-0001", proof)

        assertThat(accepted).isEqualTo(proof == correct)
    }

    @Test
    fun `a correct proof for a different sender is rejected`() {
        assertThat(verifier.verify("0000", nonce, "mac-device-0002", correct)).isFalse()
    }

    @Test
    fun `a correct proof for a different nonce is rejected`() {
        assertThat(verifier.verify("0000", Nonce("/////////////////////w=="), "mac-device-0001", correct)).isFalse()
    }
}
