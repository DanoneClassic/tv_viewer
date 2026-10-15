package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * T8.5: what keeps a stream smooth (a Wi-Fi low-latency lock, the screen kept on) is held exactly
 * while a stream runs, taken once when it starts and given back once when it ends.
 */
class StreamingHoldTest {
    private val hold = RecordingHold()
    private val driver = StreamingHoldDriver(hold)

    private val config = StreamConfig(VideoConfig("h264", 1920, 1080, 60, 8_000_000), audio = null)
    private fun streaming(lastFrameAt: Long = 0) = SessionState.Streaming("mac-1", config, lastFrameAt = lastFrameAt, lastPingSentAt = 0)
    private val connected = SessionState.Connected("mac-1", lastFrameAt = 0, lastPingSentAt = 0)

    @Test
    fun `nothing is held while no stream runs`() {
        driver.onState(SessionState.Advertising)
        driver.onState(SessionState.Handshaking(since = 0))
        driver.onState(connected)

        assertThat(hold.calls).isEmpty()
    }

    @Test
    fun `a stream that starts takes the hold`() {
        driver.onState(connected)
        driver.onState(streaming())

        assertThat(hold.calls).containsExactly("acquire")
    }

    @Test
    fun `a running stream takes the hold only once, however often its state changes`() {
        driver.onState(streaming(lastFrameAt = 0))
        driver.onState(streaming(lastFrameAt = 1_000))
        driver.onState(streaming(lastFrameAt = 2_000))

        assertThat(hold.calls).containsExactly("acquire")
    }

    @Test
    fun `a stream that stops gives the hold back`() {
        driver.onState(streaming())
        driver.onState(connected)

        assertThat(hold.calls).containsExactly("acquire", "release")
    }

    @Test
    fun `a session that ends while streaming gives the hold back once`() {
        driver.onState(streaming())
        driver.onState(SessionState.Advertising)
        driver.onState(SessionState.Advertising)

        assertThat(hold.calls).containsExactly("acquire", "release")
    }

    @Test
    fun `the next stream takes the hold again`() {
        driver.onState(streaming())
        driver.onState(connected)
        driver.onState(streaming())

        assertThat(hold.calls).containsExactly("acquire", "release", "acquire")
    }

    @Test
    fun `closing gives back a hold that is taken`() {
        driver.onState(streaming())

        driver.close()

        assertThat(hold.calls).containsExactly("acquire", "release")
    }

    @Test
    fun `closing without a stream gives nothing back`() {
        driver.onState(connected)

        driver.close()
        driver.close()

        assertThat(hold.calls).isEmpty()
    }

    private class RecordingHold : StreamingHold {
        val calls = mutableListOf<String>()

        override fun acquire() {
            calls += "acquire"
        }

        override fun release() {
            calls += "release"
        }
    }
}
