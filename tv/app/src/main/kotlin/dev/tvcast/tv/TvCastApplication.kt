package dev.tvcast.tv

import android.app.Application
import android.net.ConnectivityManager
import android.util.Log
import dev.tvcast.domain.LifecycleEvent
import dev.tvcast.platform.AndroidNetworkMonitor
import dev.tvcast.transport.ReceiverLifecycleDriver

/**
 * Holds the receiver for the whole process, so an activity that is recreated, the app going to the
 * background and back, or the [ReceiverService] being started again, finds the same control server
 * (and its in-memory ADR-006 pairing back-off). Only process death resets it (docs/protocol.md §2.4).
 * The service starts and stops serving; the activity reports whether it is shown (ADR-007).
 */
class TvCastApplication : Application() {
    val runtime: ReceiverRuntime by lazy { ReceiverRuntime(this) }

    /** The service's start and end, foreground changes (from the activity) and network changes, applied one at a time off the main thread. */
    val lifecycle: ReceiverLifecycleDriver by lazy {
        ReceiverLifecycleDriver(runtime, onFailure = { effect, error -> Log.w(TAG, "$effect failed", error) })
    }

    override fun onCreate() {
        super.onCreate()
        AndroidNetworkMonitor(getSystemService(ConnectivityManager::class.java)) { addresses ->
            lifecycle.report(LifecycleEvent.NetworkChanged(addresses))
        }.start()
    }

    private companion object {
        const val TAG = "TvCast"
    }
}
