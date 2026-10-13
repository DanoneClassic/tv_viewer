package dev.tvcast.transport

import dev.tvcast.domain.StreamMetrics
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport

/**
 * The HUD's numbers for one report period (docs/protocol.md §4.10) from the period's packet counts,
 * its [measurements] and the control connection's smoothed [rttMs] (null before the first PONG).
 */
fun streamMetricsOf(report: VideoReport, measurements: VideoMeasurements, rttMs: Long?): StreamMetrics {
    val windowMs = measurements.windowMs.toDouble()
    val expected = report.received + report.lost
    return StreamMetrics(
        rttMs = rttMs,
        decodeMs = measurements.decodeMs,
        jitterMs = measurements.jitterMs,
        fps = perSecond(measurements.renderedFrames.toDouble(), windowMs),
        bitrateMbps = perSecond(measurements.bytes * BITS_PER_BYTE, windowMs) / BITS_PER_MEGABIT,
        lossPercent = if (expected == 0L) 0.0 else report.lost * PERCENT / expected,
        frameAgeMs = rttMs?.let { frameAgeMs(it, measurements.decodeMs) },
        stalls = measurements.stalls,
        maxFrameGapMs = measurements.maxFrameGapMs,
    )
}

/** Half a round trip (the one-way network delay) plus the receive-to-render time, half a millisecond rounding up. */
private fun frameAgeMs(rttMs: Long, decodeMs: Long): Long = (rttMs + 2 * decodeMs + 1) / 2

private fun perSecond(amount: Double, windowMs: Double): Double = if (windowMs <= 0) 0.0 else amount * MS_PER_SECOND / windowMs

private const val MS_PER_SECOND = 1_000.0
private const val BITS_PER_BYTE = 8.0
private const val BITS_PER_MEGABIT = 1_000_000.0
private const val PERCENT = 100.0
