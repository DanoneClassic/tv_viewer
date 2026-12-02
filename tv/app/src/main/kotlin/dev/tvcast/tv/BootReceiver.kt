package dev.tvcast.tv

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** ADR-007: starts the receiver's service after boot and after an app update (see [ServiceStarts]). */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (ServiceStarts.on(intent.action)) ReceiverService.start(context)
    }
}
