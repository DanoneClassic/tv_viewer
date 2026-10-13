package dev.tvcast.presentation

import dev.tvcast.domain.StreamMetrics
import java.util.Locale

/** What a row of the debug HUD measures (docs/protocol.md §4.10); each has a localized label string. */
enum class HudLabel { RTT, DECODE, JITTER, FPS, BITRATE, LOSS, FRAME_AGE }

/** One HUD row: the [label] and the already-formatted [value] that goes into the label's string. */
data class HudRow(val label: HudLabel, val value: String)

/**
 * The HUD's rows for [metrics]. The numbers are written here, not by the resource strings, so that
 * decimals follow [locale] and a string with a number in it stays a plain string.
 */
fun hudRows(metrics: StreamMetrics, locale: Locale = Locale.getDefault()): List<HudRow> = listOf(
    HudRow(HudLabel.RTT, whole(metrics.rttMs)),
    HudRow(HudLabel.DECODE, whole(metrics.decodeMs)),
    HudRow(HudLabel.JITTER, whole(metrics.jitterMs)),
    HudRow(HudLabel.FPS, oneDecimal(metrics.fps, locale)),
    HudRow(HudLabel.BITRATE, oneDecimal(metrics.bitrateMbps, locale)),
    HudRow(HudLabel.LOSS, oneDecimal(metrics.lossPercent, locale)),
    HudRow(HudLabel.FRAME_AGE, whole(metrics.frameAgeMs)),
)

private const val UNKNOWN = "–"

private fun whole(ms: Long?): String = ms?.toString() ?: UNKNOWN

private fun oneDecimal(value: Double, locale: Locale): String = String.format(locale, "%.1f", value)
