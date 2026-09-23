package dev.tvcast.domain

/**
 * Port for the receiver's list of paired senders: senderDeviceId → pairingToken
 * (docs/protocol.md §2.4). Implemented by `PrefsTrustStore` in :platform.
 */
interface TrustStore {
    fun get(senderId: String): String?

    fun put(senderId: String, token: String)
}
