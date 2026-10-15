package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * T8.5: while streaming the Wi-Fi radio must not doze between packets (power save is what turns a
 * steady stream into periodic hitches). Android 10 (API 29) has a lock for exactly that; older
 * releases only have the high-performance lock.
 */
class WifiLockModeTest {

    @ParameterizedTest(name = "API {0} -> {1}")
    @CsvSource("28, HIGH_PERF", "29, LOW_LATENCY", "30, LOW_LATENCY", "35, LOW_LATENCY")
    fun `the low-latency lock is used where the system has it, else the high-performance lock`(sdkInt: Int, mode: WifiLockMode) {
        assertThat(wifiLockModeFor(sdkInt)).isEqualTo(mode)
    }
}
