package dev.tvcast.transport

import dev.tvcast.transport.support.FakeClock
import dev.tvcast.transport.support.RecordingSessionLog
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** A warning that can fire per frame must not flood logcat (and slow the TV down): one line per interval, with a count of the rest. */
class RateLimitedWarningTest {
    private val log = RecordingSessionLog()
    private val clock = FakeClock()
    private val warning = RateLimitedWarning(log, clock, intervalMs = 250)

    @Test
    fun `the first warning is written at once`() {
        warning.warn("declined frame")

        assertThat(log.warnLines).containsExactly("declined frame")
    }

    @Test
    fun `warnings inside the interval are held back`() {
        warning.warn("declined frame")
        clock.set(249)
        warning.warn("declined frame")

        assertThat(log.warnLines).hasSize(1)
    }

    @Test
    fun `the next warning after the interval counts what was held back`() {
        warning.warn("declined frame")
        clock.set(100)
        warning.warn("declined frame")
        clock.set(200)
        warning.warn("declined frame")
        clock.set(250)
        warning.warn("declined frame")

        assertThat(log.warnLines).containsExactly("declined frame", "declined frame (+2 suppressed)")
    }

    @Test
    fun `the count starts again after it was reported`() {
        warning.warn("declined frame")
        clock.set(10)
        warning.warn("declined frame")
        clock.set(250)
        warning.warn("declined frame")
        clock.set(500)
        warning.warn("declined frame")

        assertThat(log.warnLines.last()).isEqualTo("declined frame")
    }

    @Test
    fun `the interval is measured from the previous written line even when the clock is far from zero`() {
        clock.set(1_000)
        warning.warn("declined frame")
        clock.set(1_100)
        warning.warn("declined frame")

        assertThat(log.warnLines).hasSize(1)
    }
}
