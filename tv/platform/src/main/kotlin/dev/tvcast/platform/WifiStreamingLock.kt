package dev.tvcast.platform

import android.net.wifi.WifiManager
import android.os.Build
import dev.tvcast.domain.StreamingHold

/** Which Wi-Fi lock keeps the radio out of power save while streaming. */
enum class WifiLockMode { LOW_LATENCY, HIGH_PERF }

/** Android 10 (API 29) added the low-latency lock; before it the high-performance lock is the best there is. */
fun wifiLockModeFor(sdkInt: Int): WifiLockMode =
    if (sdkInt >= Build.VERSION_CODES.Q) WifiLockMode.LOW_LATENCY else WifiLockMode.HIGH_PERF

/** Holds nothing: for a TV with no Wi-Fi to keep awake. */
object NoStreamingHold : StreamingHold {
    override fun acquire() = Unit

    override fun release() = Unit
}

/** The Wi-Fi lock, or [NoStreamingHold] on a box without a Wi-Fi service (Ethernet only), where getSystemService gives null. */
fun wifiStreamingHold(wifi: WifiManager?): StreamingHold = wifi?.let(::WifiStreamingLock) ?: NoStreamingHold

/**
 * A Wi-Fi lock as a [StreamingHold] (T8.5): Wi-Fi power save delays packets in bursts, which shows
 * as periodic hitches in the picture. Not reference counted, so a second acquire or release is
 * harmless. On a wired TV the lock simply does nothing.
 */
class WifiStreamingLock(wifi: WifiManager, sdkInt: Int = Build.VERSION.SDK_INT) : StreamingHold {
    private val lock = wifi.createWifiLock(systemMode(wifiLockModeFor(sdkInt)), TAG).apply { setReferenceCounted(false) }

    override fun acquire() = lock.acquire()

    override fun release() {
        if (lock.isHeld) lock.release()
    }

    private companion object {
        const val TAG = "tvcast:streaming"

        @Suppress("DEPRECATION", "InlinedApi") // HIGH_PERF is deprecated from API 29, where LOW_LATENCY replaces it.
        fun systemMode(mode: WifiLockMode): Int = when (mode) {
            WifiLockMode.LOW_LATENCY -> WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            WifiLockMode.HIGH_PERF -> WifiManager.WIFI_MODE_FULL_HIGH_PERF
        }
    }
}
