package dev.tvcast.receivercli

import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

class CliOptionsTest {

    @Test
    fun `without arguments the cli listens on an ephemeral port with a random pin`() {
        val options = CliOptions.parse(emptyList())

        assertThat(options.port).isEqualTo(0)
        assertThat(options.pin).isNull()
        assertThat(options.deviceId).isEqualTo("tv-cli")
        assertThat(options.deviceName).isEqualTo("TV Cast CLI")
    }

    @Test
    fun `every option is read from its flag`() {
        val options = CliOptions.parse(
            listOf("--port", "47800", "--pin", "0042", "--device-id", "tv-9", "--device-name", "Kitchen"),
        )

        assertThat(options).isEqualTo(CliOptions(port = 47800, pin = "0042", deviceId = "tv-9", deviceName = "Kitchen"))
    }

    @ParameterizedTest
    @ValueSource(strings = ["12", "12345", "abcd", "12a4", " 123"])
    fun `a pin that is not four digits is rejected`(pin: String) {
        assertThatThrownBy { CliOptions.parse(listOf("--pin", pin)) }
            .isInstanceOf(IllegalArgumentException::class.java)
            .hasMessageContaining("--pin")
    }

    @ParameterizedTest
    @ValueSource(strings = ["-1", "65536", "http"])
    fun `a port outside 0 to 65535 is rejected`(port: String) {
        assertThatThrownBy { CliOptions.parse(listOf("--port", port)) }
            .isInstanceOf(IllegalArgumentException::class.java)
            .hasMessageContaining("--port")
    }

    @Test
    fun `an unknown flag is rejected by name`() {
        assertThatThrownBy { CliOptions.parse(listOf("--bogus", "1")) }
            .isInstanceOf(IllegalArgumentException::class.java)
            .hasMessageContaining("--bogus")
    }

    @Test
    fun `a flag without a value is rejected by name`() {
        assertThatThrownBy { CliOptions.parse(listOf("--pin")) }
            .isInstanceOf(IllegalArgumentException::class.java)
            .hasMessageContaining("--pin")
    }
}
