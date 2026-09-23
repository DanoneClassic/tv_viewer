package dev.tvcast.transport

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class TransportModuleTest {

    @Test
    fun `module name identifies the transport module`() {
        assertThat(TransportModule.NAME).isEqualTo("transport")
    }

    @Test
    fun `transport depends on domain and protocol module names`() {
        assertThat(TransportModule.DEPENDS_ON)
            .containsExactly(dev.tvcast.domain.DomainModule.NAME, dev.tvcast.protocol.ProtocolModule.NAME)
    }
}
