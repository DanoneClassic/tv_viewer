package dev.tvcast.domain.support

import dev.tvcast.domain.TrustStore

/** In-memory [TrustStore] fake: senderDeviceId → pairingToken. */
class InMemoryTrustStore(initial: Map<String, String> = emptyMap()) : TrustStore {
    private val tokens = initial.toMutableMap()

    override fun get(senderId: String): String? = tokens[senderId]

    override fun put(senderId: String, token: String) {
        tokens[senderId] = token
    }
}
