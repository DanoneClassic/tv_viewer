package dev.tvcast.domain

/**
 * What this receiver announces about itself in every HELLO_ACK (docs/protocol.md §2.2),
 * including the one protocol version it speaks. The composition root builds it once.
 */
data class ReceiverIdentity(
    val protocolVersion: Int,
    val deviceId: String,
    val deviceName: String,
    val display: DisplayMode,
    val videoCodecs: List<String>,
    val audioCodecs: List<String>,
)

/** The TV's current output mode, as announced in HELLO_ACK `display`. */
data class DisplayMode(val width: Int, val height: Int, val refreshHz: Int)
