package dev.tvcast.presentation

import dev.tvcast.domain.StreamMetrics
import kotlin.math.roundToLong

/** What a row of the debug HUD measures (docs/protocol.md §4.10); each has a localized label string. */
enum class HudLabel { RTT, DECODE, JITTER, FPS, BITRATE, LOSS, FRAME_AGE, STALLS, MAX_GAP }

/** One HUD row: the [label] and the already-formatted [value] that goes into the label's string. */
data class HudRow(val label: HudLabel, val value: String)

/**
 * The HUD's rows for [metrics]. The numbers are written here, not by the resource strings, so that
 * a string with a number in it stays a plain string; the person's locale only decides the
 * [decimalSeparator] (the layer takes no `java.util.Locale`, so the view looks the separator up).
 */
fun hudRows(metrics: StreamMetrics, decimalSeparator: Char): List<HudRow> = listOf(
    HudRow(HudLabel.RTT, whole(metrics.rttMs)),
    HudRow(HudLabel.DECODE, whole(metrics.decodeMs)),
    HudRow(HudLabel.JITTER, whole(metrics.jitterMs)),
    HudRow(HudLabel.FPS, oneDecimal(metrics.fps, decimalSeparator)),
    HudRow(HudLabel.BITRATE, oneDecimal(metrics.bitrateMbps, decimalSeparator)),
    HudRow(HudLabel.LOSS, oneDecimal(metrics.lossPercent, decimalSeparator)),
    HudRow(HudLabel.FRAME_AGE, whole(metrics.frameAgeMs)),
    HudRow(HudLabel.STALLS, whole(metrics.stalls)),
    HudRow(HudLabel.MAX_GAP, whole(metrics.maxFrameGapMs)),
)

private const val UNKNOWN = "–"
private const val TENTHS = 10

private fun whole(value: Long?): String = value?.toString() ?: UNKNOWN

private fun oneDecimal(value: Double, separator: Char): String {
    val tenths = (value * TENTHS).roundToLong()
    return "${tenths / TENTHS}$separator${tenths % TENTHS}"
}
