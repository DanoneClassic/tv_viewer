package dev.tvcast.tv

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import dev.tvcast.domain.LifecycleEvent

/**
 * ADR-007: the foreground service (`connectedDevice`) the receiver serves from, whether or not its
 * app is shown. Its lifetime is the receiver's serving lifetime: it reports itself started and
 * stopped to the lifecycle driver, which starts and stops the process-wide [ReceiverRuntime] (kept by
 * [TvCastApplication], so the activity reads its state at once and the ADR-006 back-off outlives a
 * restart of the service). It is started after boot or an update ([BootReceiver]) and whenever the
 * app is shown, and asks to be started again if the system ends it.
 */
class ReceiverService : Service() {
    private val app: TvCastApplication get() = application as TvCastApplication

    /** Whether this instance told the driver it started; only then may its end stop serving (the activity may serve meanwhile). */
    private var reportedStart = false

    override fun onCreate() {
        super.onCreate()
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification(), CONNECTED_DEVICE)
        } catch (e: RuntimeException) {
            // Not allowed to run in the foreground now (Android 12+ background start rules): nothing to serve from.
            Log.w(TAG, "foreground service refused", e)
            stopSelf()
            return
        }
        app.lifecycle.report(LifecycleEvent.ServiceStarted)
        reportedStart = true
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int = START_STICKY

    override fun onDestroy() {
        if (reportedStart) app.lifecycle.report(LifecycleEvent.ServiceStopped)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /** Low priority and silent: on a TV it is rarely seen at all; it only keeps the receiver alive. */
    private fun notification(): Notification {
        val channel = NotificationChannel(CHANNEL_ID, getString(R.string.service_channel), NotificationManager.IMPORTANCE_MIN)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(getString(R.string.service_text))
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setOngoing(true)
            .setSilent(true)
            .build()
    }

    companion object {
        private const val TAG = "TvCast"
        private const val CHANNEL_ID = "receiver"
        private const val NOTIFICATION_ID = 1

        private val CONNECTED_DEVICE =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE else 0

        /** Starts the service, or does nothing if it runs already; logs when the system refuses. */
        fun start(context: Context) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, ReceiverService::class.java))
            } catch (e: IllegalStateException) {
                // ForegroundServiceStartNotAllowedException (Android 12+) is one: the next start (the app shown) tries again.
                Log.w(TAG, "receiver service not started", e)
            }
        }
    }
}
