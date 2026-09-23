package dev.tvcast.receivercli

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class GreetingTest {

    @Test
    fun `greeting identifies the receiver cli`() {
        assertThat(greeting()).isEqualTo("tvcast receiver-cli")
    }
}
