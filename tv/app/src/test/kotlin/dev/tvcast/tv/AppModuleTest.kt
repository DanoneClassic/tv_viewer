package dev.tvcast.tv

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class AppModuleTest {

    @Test
    fun `module name identifies the app module`() {
        assertThat(AppModule.NAME).isEqualTo("app")
    }
}
