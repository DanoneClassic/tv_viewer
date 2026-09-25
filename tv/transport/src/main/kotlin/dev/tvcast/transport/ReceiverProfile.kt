package dev.tvcast.transport

import dev.tvcast.protocol.ControlMessage

/** What this receiver announces about itself in every HELLO_ACK (docs/protocol.md §2.2). */
data class ReceiverProfile(
    val deviceId: String,
    val deviceName: String,
    val display: ControlMessage.Display,
    val videoCodecs: List<String>,
    val audioCodecs: List<String>,
)
