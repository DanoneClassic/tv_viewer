package dev.tvcast.transport

/** Brings the TV app's screen to the foreground from the background (ADR-007); the app's composition root implements it. */
fun interface ForegroundLauncher {
    /**
     * Asks for the app's screen; true when it was asked for, false when the app may not start it
     * (Android: no "Display over other apps" permission). Throwing counts as false.
     */
    fun bringToForeground(): Boolean
}
