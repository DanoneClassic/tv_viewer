package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/** docs/protocol.md §4 rule 3: at most one KEYFRAME_REQUEST per 250 ms, inclusive. */
class KeyframeRequestLimiterTest {

    @Test
    fun `the first request is always allowed`() {
        assertThat(KeyframeRequestLimiter().tryAcquire(nowMs = 5_000)).isTrue()
    }

    @ParameterizedTest
    @CsvSource("249, false", "250, true", "251, true", "0, false")
    fun `a further request is allowed once 250 ms have passed since the last one`(elapsedMs: Long, allowed: Boolean) {
        val limiter = KeyframeRequestLimiter()
        limiter.tryAcquire(nowMs = 1_000)

        assertThat(limiter.tryAcquire(nowMs = 1_000 + elapsedMs)).isEqualTo(allowed)
    }

    @Test
    fun `a refused attempt does not restart the interval`() {
        val limiter = KeyframeRequestLimiter()
        limiter.tryAcquire(nowMs = 0)
        limiter.tryAcquire(nowMs = 200)

        assertThat(limiter.tryAcquire(nowMs = 250)).isTrue()
    }

    @Test
    fun `the interval is measured from the most recent request sent`() {
        val limiter = KeyframeRequestLimiter()
        limiter.tryAcquire(nowMs = 0)
        limiter.tryAcquire(nowMs = 300)

        assertThat(limiter.tryAcquire(nowMs = 500)).isFalse()
        assertThat(limiter.tryAcquire(nowMs = 550)).isTrue()
    }
}
