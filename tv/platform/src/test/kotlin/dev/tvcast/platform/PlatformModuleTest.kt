package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class PlatformModuleTest {

    @Test
    fun `module name identifies the platform module`() {
        assertThat(PlatformModule.NAME).isEqualTo("platform")
    }
}
