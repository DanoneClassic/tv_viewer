package dev.tvcast.transport

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * ADR-007: the app comes forward on its own only with the one-time "Display over other apps"
 * permission; without it nothing is started and the sender hears BYE user.
 */
class PermittedForegroundLauncherTest {

    private var starts = 0

    @Test
    fun `with the permission the app is started and the session hears it was asked for`() {
        val launcher = PermittedForegroundLauncher(isPermitted = { true }, start = { starts++ })

        assertThat(launcher.bringToForeground()).isTrue()
        assertThat(starts).isEqualTo(1)
    }

    @Test
    fun `without the permission nothing is started and the session hears it may not`() {
        val launcher = PermittedForegroundLauncher(isPermitted = { false }, start = { starts++ })

        assertThat(launcher.bringToForeground()).isFalse()
        assertThat(starts).isZero()
    }

    /** The person may grant or revoke it in Settings at any time, so it is asked for every sender. */
    @Test
    fun `the permission is checked anew for every sender`() {
        var permitted = false
        val launcher = PermittedForegroundLauncher(isPermitted = { permitted }, start = { starts++ })

        launcher.bringToForeground()
        permitted = true
        launcher.bringToForeground()

        assertThat(starts).isEqualTo(1)
    }
}
