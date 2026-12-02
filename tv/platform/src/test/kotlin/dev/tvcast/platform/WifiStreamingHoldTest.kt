package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatCode
import org.junit.jupiter.api.Test

/** An Ethernet-only TV box has no Wi-Fi service at all: streaming must still start, with nothing to hold. */
class WifiStreamingHoldTest {

    @Test
    fun `without a Wi-Fi service the hold does nothing`() {
        val hold = wifiStreamingHold(wifi = null)

        assertThat(hold).isSameAs(NoStreamingHold)
        assertThatCode {
            hold.acquire()
            hold.release()
        }.doesNotThrowAnyException()
    }
}
