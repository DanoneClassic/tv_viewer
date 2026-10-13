package dev.tvcast.domain

/**
 * What the debug HUD shows about the running stream (docs/protocol.md §4.10), one snapshot per
 * report period.
 *
 * [rttMs] is the smoothed control-connection round trip, null until the first PONG; [frameAgeMs] is
 * the estimated age of a frame when it is rendered (half a round trip plus [decodeMs]) and is
 * unknown without a round trip. [fps] counts frames rendered, [bitrateMbps] the video received,
 * [lossPercent] the packets lost of those that should have arrived. [stalls] counts the frames that
 * came more than 100 ms after the previous one (a hitch the viewer sees), [maxFrameGapMs] is the
 * period's longest gap between two frames.
 */
data class StreamMetrics(
    val rttMs: Long?,
    val decodeMs: Long,
    val jitterMs: Long,
    val fps: Double,
    val bitrateMbps: Double,
    val lossPercent: Double,
    val frameAgeMs: Long?,
    val stalls: Long = 0,
    val maxFrameGapMs: Long = 0,
)
