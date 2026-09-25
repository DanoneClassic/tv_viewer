package dev.tvcast.transport

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.Test
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Session timeouts and the 1 s PING are only as precise as the tick; it must fire at least every 250 ms. */
class SessionTickerTest {

    @Test
    fun `ticks once per interval in virtual time`() = runTest {
        val ticks = SessionTicker(interval = 250.milliseconds).ticks().take(4).toList()

        assertThat(ticks).hasSize(4)
        assertThat(currentTime).isEqualTo(1_000L)
    }

    @Test
    fun `first tick comes after one interval, not immediately`() = runTest {
        SessionTicker(interval = 40.milliseconds).ticks().take(1).toList()

        assertThat(currentTime).isEqualTo(40L)
    }

    @Test
    fun `ticks do not pile up while the collector is busy`() = runTest {
        SessionTicker(interval = 250.milliseconds).ticks().take(3).collect { delay(1_000) }

        assertThat(currentTime).isEqualTo(3 * (250L + 1_000L))
    }

    @Test
    fun `default interval is at most 250 ms`() {
        assertThat(SessionTicker().interval).isLessThanOrEqualTo(250.milliseconds).isGreaterThan(Duration.ZERO)
    }

    @Test
    fun `accepts exactly 250 ms`() {
        assertThat(SessionTicker(interval = 250.milliseconds).interval).isEqualTo(250.milliseconds)
    }

    @Test
    fun `rejects an interval slower than 250 ms`() {
        assertThatThrownBy { SessionTicker(interval = 251.milliseconds) }
            .isInstanceOf(IllegalArgumentException::class.java)
    }

    @Test
    fun `rejects a zero interval`() {
        assertThatThrownBy { SessionTicker(interval = Duration.ZERO) }
            .isInstanceOf(IllegalArgumentException::class.java)
    }
}
