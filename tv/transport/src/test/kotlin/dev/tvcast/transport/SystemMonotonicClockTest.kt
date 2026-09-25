package dev.tvcast.transport

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class SystemMonotonicClockTest {

    @Test
    fun `reports whole milliseconds of the monotonic nanosecond source`() {
        val clock = SystemMonotonicClock(nanoTime = { 5_999_999L })

        assertThat(clock.nowMs()).isEqualTo(5L)
    }

    @Test
    fun `default clock follows System nanoTime`() {
        val clock = SystemMonotonicClock()

        val before = System.nanoTime() / 1_000_000
        val now = clock.nowMs()
        val after = System.nanoTime() / 1_000_000

        assertThat(now).isBetween(before, after)
    }
}
