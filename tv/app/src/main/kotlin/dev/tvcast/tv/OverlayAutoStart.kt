package dev.tvcast.tv

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import dev.tvcast.presentation.AutoStartPermission

/**
 * ADR-007: "Display over other apps" (`SYSTEM_ALERT_WINDOW`) is what lets the receiver start its
 * activity from the background; the idle screen asks for it once, and the answer is kept here.
 */
class OverlayAutoStart(private val context: Context) : AutoStartPermission {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    override fun isGranted(): Boolean = Settings.canDrawOverlays(context)

    override fun wasAnswered(): Boolean = prefs.getBoolean(ANSWERED_KEY, false)

    override fun markAnswered() {
        prefs.edit().putBoolean(ANSWERED_KEY, true).apply()
    }

    companion object {
        private const val PREFS_NAME = "tvcast_ui"
        private const val ANSWERED_KEY = "autostart_answered"

        /**
         * Opens the system setting for this app. Some TV builds have no screen for it; this app's
         * details page (where "Special app access" or the permission list lives) is the fallback.
         */
        fun openSetting(activity: Activity) {
            val app = Uri.parse("package:${activity.packageName}")
            val choices = listOf(
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, app),
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app),
            )
            choices.firstOrNull { tryStart(activity, it) }
        }

        private fun tryStart(activity: Activity, intent: Intent): Boolean = try {
            activity.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }
}
