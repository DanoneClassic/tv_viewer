package dev.tvcast.receivercli

import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.RandomSource
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class FixedPinRandomSourceTest {

    private val inner = object : RandomSource {
        override fun nextInt(bound: Int): Int = 1
        override fun nextBytes(size: Int): ByteArray = ByteArray(size) { 7 }
    }

    @Test
    fun `the pin generator draws the fixed pin, leading zeros included`() {
        assertThat(PinGenerator(FixedPinRandomSource("0042", inner)).next()).isEqualTo("0042")
    }

    @Test
    fun `random bytes still come from the wrapped source`() {
        assertThat(FixedPinRandomSource("0042", inner).nextBytes(3)).containsExactly(7, 7, 7)
    }
}
