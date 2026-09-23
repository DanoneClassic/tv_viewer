package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class DomainModuleTest {

    @Test
    fun `module name identifies the domain module`() {
        assertThat(DomainModule.NAME).isEqualTo("domain")
    }
}
