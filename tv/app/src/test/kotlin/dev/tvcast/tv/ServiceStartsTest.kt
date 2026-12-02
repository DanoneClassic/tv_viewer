package dev.tvcast.tv

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/** ADR-007: the receiver's service starts after boot and after an app update, and on nothing else it may hear. */
class ServiceStartsTest {

    @ParameterizedTest(name = "{0} -> {1}")
    @CsvSource(
        "android.intent.action.BOOT_COMPLETED, true",
        "android.intent.action.MY_PACKAGE_REPLACED, true",
        "android.intent.action.LOCKED_BOOT_COMPLETED, false",
        "android.intent.action.PACKAGE_REPLACED, false",
        "'', false",
    )
    fun `the service starts after boot and after an app update`(action: String, starts: Boolean) {
        assertThat(ServiceStarts.on(action)).isEqualTo(starts)
    }

    @org.junit.jupiter.api.Test
    fun `a broadcast without an action starts nothing`() {
        assertThat(ServiceStarts.on(null)).isFalse()
    }
}
