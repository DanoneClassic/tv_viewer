package dev.tvcast.protocol

import kotlin.math.abs

/**
 * RECEIVER_REPORT's `jitterMs` (docs/protocol.md §4.8): the mean absolute deviation of the time
 * between consecutive frames' arrival from the time their 90 kHz timestamps say it should be.
 * Only the difference of two timestamps matters, so the u32 wrap is harmless.
 *
 * The previous frame survives [take], so an interval that straddles two reports is not lost.
 *
 * Not thread-safe: owned by the single receive-loop thread.
 */
class JitterMeter {
    private var previous: Arrival? = null
    private var deviationSumUs = 0L
    private var intervals = 0L

    /** A frame completed at [arrivedAtMs] with 90 kHz [timestamp]. */
    fun onFrame(timestamp: Long, arrivedAtMs: Long) {
        val last = previous
        if (last != null) {
            val actualUs = (arrivedAtMs - last.arrivedAtMs) * US_PER_MS
            deviationSumUs += abs(actualUs - ticksToUs(timestamp - last.timestamp))
            intervals++
        }
        previous = Arrival(timestamp, arrivedAtMs)
    }

    /** The mean deviation since the previous call, rounded half up to ms; 0 when no interval was completed. */
    fun take(): Long {
        val mean = if (intervals == 0L) 0L else (2 * deviationSumUs + intervals * US_PER_MS) / (2 * intervals * US_PER_MS)
        deviationSumUs = 0
        intervals = 0
        return mean
    }

    private class Arrival(val timestamp: Long, val arrivedAtMs: Long)

    private companion object {
        const val US_PER_MS = 1_000L
        const val TICKS_PER_MS = 90L

        /** The timestamp difference as microseconds, across the u32 wrap. */
        fun ticksToUs(ticks: Long): Long = ticks.toInt() * US_PER_MS / TICKS_PER_MS
    }
}
