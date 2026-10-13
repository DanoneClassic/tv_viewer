package dev.tvcast.domain

/**
 * What the debug HUD shows about the running stream (docs/protocol.md §4.10), one snapshot per
 * report period.
 *
 * [rttMs] is the smoothed control-connection round trip, null until the first PONG; [frameAgeMs] is
 * the estimated age of a frame when it is rendered (half a round trip plus [decodeMs]) and is
 * unknown without a round trip. [fps] counts frames rendered, [bitrateMbps] the video received,
 * [lossPercent] the packets lost of those that should have arrived.
 */
data class StreamMetrics(
    val rttMs: Long?,
    val decodeMs: Long,
    val jitterMs: Long,
    val fps: Double,
    val bitrateMbps: Double,
    val lossPercent: Double,
    val frameAgeMs: Long?,
)
