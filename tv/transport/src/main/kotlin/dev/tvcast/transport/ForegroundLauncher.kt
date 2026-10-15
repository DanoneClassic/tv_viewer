package dev.tvcast.transport

/** Brings the TV app's screen to the foreground from the background (ADR-007); the app's composition root implements it. */
fun interface ForegroundLauncher {
    /**
     * Asks for the app's screen; true when it was asked for, false when the app may not start it
     * (Android: no "Display over other apps" permission). Throwing counts as false.
     */
    fun bringToForeground(): Boolean
}

/**
 * ADR-007: brings the app forward only while [isPermitted] (Android: `Settings.canDrawOverlays`,
 * the one-time "Display over other apps" grant, without which a background start is refused anyway).
 * Asked for every sender, since the person can grant or revoke it in Settings at any time.
 */
class PermittedForegroundLauncher(
    private val isPermitted: () -> Boolean,
    private val start: () -> Unit,
) : ForegroundLauncher {
    override fun bringToForeground(): Boolean {
        if (!isPermitted()) return false
        start()
        return true
    }
}
