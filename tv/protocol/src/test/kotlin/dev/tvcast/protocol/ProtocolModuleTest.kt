package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class ProtocolModuleTest {

    @Test
    fun `module name identifies the protocol module`() {
        assertThat(ProtocolModule.NAME).isEqualTo("protocol")
    }
}
