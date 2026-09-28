package dev.tvcast.transport

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.security.SecureRandom

class SecureRandomSourceTest {

    /** Records what the adapter asks of the CSPRNG and answers with fixed, recognisable values. */
    private class RecordingSecureRandom : SecureRandom() {
        val boundsAsked = mutableListOf<Int>()

        override fun nextInt(bound: Int): Int {
            boundsAsked += bound
            return bound - 1
        }

        override fun nextBytes(bytes: ByteArray) {
            for (i in bytes.indices) bytes[i] = (i + 1).toByte()
        }
    }

    @Test
    fun `nextInt delegates the bound to SecureRandom so there is no modulo bias`() {
        val csprng = RecordingSecureRandom()

        val value = SecureRandomSource(csprng).nextInt(10_000)

        assertThat(value).isEqualTo(9_999)
        assertThat(csprng.boundsAsked).containsExactly(10_000)
    }

    @Test
    fun `nextBytes returns exactly the requested number of CSPRNG bytes`() {
        val bytes = SecureRandomSource(RecordingSecureRandom()).nextBytes(16)

        assertThat(bytes).containsExactly(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)
    }

    @Test
    fun `default source draws values inside the bound`() {
        val source = SecureRandomSource()

        val values = List(200) { source.nextInt(3) }

        assertThat(values).allSatisfy { assertThat(it).isBetween(0, 2) }
        assertThat(source.nextBytes(32)).hasSize(32)
    }
}
