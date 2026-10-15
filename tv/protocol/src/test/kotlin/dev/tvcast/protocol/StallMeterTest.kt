package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * The HUD's stall count (T8.5): a frame whose arrival came more than 100 ms after the previous
 * frame's is a stall the person can see as a hitch; the longest gap says how bad the worst one was.
 */
class StallMeterTest {
    private val meter = StallMeter()

    private fun arrivals(vararg atMs: Long) = atMs.forEach(meter::onFrame)

    @Test
    fun `a period without frames has no stalls and no gap`() {
        assertThat(meter.take()).isEqualTo(Stalls(count = 0, maxGapMs = 0))
    }

    @Test
    fun `the first frame of a stream has no gap to measure`() {
        arrivals(5_000)

        assertThat(meter.take()).isEqualTo(Stalls(count = 0, maxGapMs = 0))
    }

    @ParameterizedTest(name = "a gap of {0} ms counts {1} stalls")
    @CsvSource("16, 0", "99, 0", "100, 0", "101, 1", "450, 1")
    fun `only a gap longer than 100 ms is a stall`(gapMs: Long, stalls: Long) {
        arrivals(1_000, 1_000 + gapMs)

        assertThat(meter.take()).isEqualTo(Stalls(count = stalls, maxGapMs = gapMs))
    }

    @Test
    fun `every stalled frame of the period is counted, and the longest gap is kept`() {
        arrivals(0, 16, 150, 166, 182, 400, 416)

        assertThat(meter.take()).isEqualTo(Stalls(count = 2, maxGapMs = 218))
    }

    @Test
    fun `each period starts from zero`() {
        arrivals(0, 300)
        meter.take()

        arrivals(316, 332)

        assertThat(meter.take()).isEqualTo(Stalls(count = 0, maxGapMs = 16))
    }

    @Test
    fun `a gap that straddles two periods is counted in the period its frame arrived in`() {
        arrivals(0, 16)
        assertThat(meter.take()).isEqualTo(Stalls(count = 0, maxGapMs = 16))

        arrivals(516)

        assertThat(meter.take()).isEqualTo(Stalls(count = 1, maxGapMs = 500))
    }

    @Test
    fun `the stall threshold can be chosen`() {
        val strict = StallMeter(thresholdMs = 50)
        strict.onFrame(0)
        strict.onFrame(51)

        assertThat(strict.take()).isEqualTo(Stalls(count = 1, maxGapMs = 51))
    }
}
