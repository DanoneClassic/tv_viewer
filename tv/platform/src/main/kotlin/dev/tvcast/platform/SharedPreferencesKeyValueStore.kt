package dev.tvcast.platform

import android.content.SharedPreferences

/** Thin `SharedPreferences` binding for [KeyValueStore]. */
class SharedPreferencesKeyValueStore(private val prefs: SharedPreferences) : KeyValueStore {
    override fun getString(key: String): String? = prefs.getString(key, null)

    override fun putString(key: String, value: String) {
        // commit(), not apply(): a token lost to a crash right after pairing would force a re-pair.
        prefs.edit().putString(key, value).commit()
    }
}
