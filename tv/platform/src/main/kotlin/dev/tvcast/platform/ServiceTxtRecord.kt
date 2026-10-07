package dev.tvcast.platform

import dev.tvcast.domain.ReceiverIdentity

/**
 * The mDNS TXT record of docs/protocol.md §1, built from the receiver's identity so the
 * advertisement can never disagree with the HELLO_ACK. Pure, so it is tested on the JVM.
 */
object ServiceTxtRecord {
    fun of(identity: ReceiverIdentity, model: String?): Map<String, String> = buildMap {
        put("v", identity.protocolVersion.toString())
        put("id", identity.deviceId.lowercase())
        put("nm", identity.deviceName)
        if (!model.isNullOrEmpty()) put("md", model)
        put("res", "${identity.display.width}x${identity.display.height}")
        put("vc", identity.videoCodecs.joinToString(","))
        put("ac", identity.audioCodecs.joinToString(","))
    }
}
