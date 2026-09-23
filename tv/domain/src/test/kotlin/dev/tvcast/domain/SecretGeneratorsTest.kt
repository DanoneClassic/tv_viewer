package dev.tvcast.domain

import dev.tvcast.domain.support.ScriptedRandomSource
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import java.util.Base64

class SecretGeneratorsTest {

    @ParameterizedTest(name = "draw {0} -> PIN {1}")
    @CsvSource(
        "0,    0000",
        "7,    0007",
        "42,   0042",
        "420,  0420",
        "1234, 1234",
        "9999, 9999",
    )
    fun `PIN is the random draw as four zero-padded decimal digits`(draw: Int, expected: String) {
        val pins = PinGenerator(ScriptedRandomSource(draw))

        assertThat(pins.next()).isEqualTo(expected)
    }

    @Test
    fun `PIN draws uniformly from all 10000 values so the highest draw is 9999`() {
        // The scripted source reduces -1 modulo the requested bound, i.e. it returns bound - 1.
        val pins = PinGenerator(ScriptedRandomSource(-1))

        assertThat(pins.next()).isEqualTo("9999")
    }

    @Test
    fun `consecutive PINs follow the random source`() {
        val pins = PinGenerator(ScriptedRandomSource(1, 2))

        assertThat(listOf(pins.next(), pins.next())).containsExactly("0001", "0002")
    }

    @Test
    fun `nonce is 16 random bytes encoded as padded standard base64`() {
        val nonce = NonceGenerator(ScriptedRandomSource(firstByte = 0)).next()

        assertThat(nonce.base64).isEqualTo("AAECAwQFBgcICQoLDA0ODw==")
        assertThat(nonce.bytes()).isEqualTo(ByteArray(16) { it.toByte() })
    }

    @Test
    fun `each nonce is freshly drawn`() {
        val nonces = NonceGenerator(ScriptedRandomSource(firstByte = 0))

        assertThat(nonces.next()).isNotEqualTo(nonces.next())
    }

    @Test
    fun `pairing token is 32 random bytes encoded as padded standard base64`() {
        val token = TokenGenerator(ScriptedRandomSource(firstByte = 1)).next()

        assertThat(Base64.getDecoder().decode(token)).isEqualTo(ByteArray(32) { (it + 1).toByte() })
        assertThat(token).isEqualTo("AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=")
    }
}
