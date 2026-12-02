package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/** docs/protocol.md §4.10: RTT smoothed as an EWMA with alpha = 1/8. */
class RttEstimatorTest {

    @Test
    fun `there is no round trip before the first sample`() {
        assertThat(RttEstimator().smoothedMs).isNull()
    }

    @Test
    fun `the first sample is the estimate`() {
        assertThat(RttEstimator().withSample(12).smoothedMs).isEqualTo(12)
    }

    @ParameterizedTest(name = "{0} -> {1} ms")
    @CsvSource(
        "'8 16',        9",    // 8 + (16 - 8) / 8
        "'8 8 8',       8",
        "'8 16 16',     10",   // 9 + (16 - 9) / 8 = 9.875
        "'100 0',       88",   // 100 - 100 / 8 = 87.5: rounded half up
        "'0 4',          1",   // 0.5: rounded half up
        "'0 3',          0",   // 0.375
        "'40 8',        36",   // 40 - 32 / 8
    )
    fun `each sample moves the estimate one eighth of the way`(samples: String, expected: Long) {
        val estimator = samples.split(' ').fold(RttEstimator()) { so_far, sample -> so_far.withSample(sample.toLong()) }

        assertThat(estimator.smoothedMs).isEqualTo(expected)
    }

    @Test
    fun `the estimate keeps its fraction between samples`() {
        // 0, then 4 four times: 0.5, 0.94, 1.32, 1.66 -> 2; rounding each step would stay at 1.
        val estimator = listOf(0L, 4, 4, 4, 4).fold(RttEstimator()) { so_far, sample -> so_far.withSample(sample) }

        assertThat(estimator.smoothedMs).isEqualTo(2)
    }

    @Test
    fun `a sample from a clock that ran backwards is ignored`() {
        val estimator = RttEstimator().withSample(10)

        assertThat(estimator.withSample(-1)).isEqualTo(estimator)
        assertThat(RttEstimator().withSample(-1).smoothedMs).isNull()
    }
}
