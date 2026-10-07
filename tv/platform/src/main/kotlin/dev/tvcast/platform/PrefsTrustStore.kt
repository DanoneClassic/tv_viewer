package dev.tvcast.platform

import dev.tvcast.domain.TrustStore

/** The slice of SharedPreferences the trust store needs; the seam that keeps it JVM-testable. */
interface KeyValueStore {
    fun getString(key: String): String?

    fun putString(key: String, value: String)
}

/** Paired senders (senderDeviceId → pairingToken), persisted in a [KeyValueStore]. */
class PrefsTrustStore(private val prefs: KeyValueStore) : TrustStore {
    override fun get(senderId: String): String? = prefs.getString(keyFor(senderId))

    override fun put(senderId: String, token: String) = prefs.putString(keyFor(senderId), token)

    // Prefixed so a sender id can never address another setting in the same file.
    private fun keyFor(senderId: String) = "trust.$senderId"
}
