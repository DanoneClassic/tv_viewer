package dev.tvcast.presentation

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class PresentationModuleTest {

    @Test
    fun `module name identifies the presentation module`() {
        assertThat(PresentationModule.NAME).isEqualTo("presentation")
    }
}
