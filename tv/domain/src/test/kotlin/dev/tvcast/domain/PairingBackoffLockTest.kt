package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

class PairingBackoffLockTest {

    @Test
    fun `an unlocked receiver has no lock left`() {
        assertThat(PairingBackoff().lockRemainingMs(now = 5_000)).isZero()
    }

    @ParameterizedTest(name = "{0} failures, {1} ms after the last: {2} ms left")
    @CsvSource(
        "1, 0, 30000",
        "1, 10000, 20000",
        "1, 30000, 0",
        "1, 40000, 0",
        "2, 0, 60000",
        "6, 0, 900000",
        "9, 0, 900000",
    )
    fun `the lock left is what ADR-006 gives for the failures so far`(failures: Int, elapsed: Long, left: Long) {
        val backoff = PairingBackoff(failures = failures, lastFailureAt = 1_000, lastWrongProofAt = 1_000)

        assertThat(backoff.lockRemainingMs(now = 1_000 + elapsed)).isEqualTo(left)
    }
}
