package dev.tvcast.protocol

/** The stalls of one period: frames that came more than the threshold after the previous one, and the longest gap. */
data class Stalls(val count: Long, val maxGapMs: Long)

/**
 * Counts visible hitches for the debug HUD (T8.5): the time between consecutive frames' arrival
 * (the last fragment of each), and how many of those gaps were longer than [thresholdMs]. The
 * previous frame survives [take], like [JitterMeter]'s, so a gap that straddles two periods is
 * counted in the period whose frame ended it.
 *
 * Not thread-safe: owned by the single receive-loop thread.
 */
class StallMeter(private val thresholdMs: Long = DEFAULT_THRESHOLD_MS) {
    private var previousMs: Long? = null
    private var count = 0L
    private var maxGapMs = 0L

    /** A frame completed at [arrivedAtMs]. */
    fun onFrame(arrivedAtMs: Long) {
        previousMs?.let { previous ->
            val gap = arrivedAtMs - previous
            if (gap > thresholdMs) count++
            maxGapMs = maxOf(maxGapMs, gap)
        }
        previousMs = arrivedAtMs
    }

    /** The stalls since the previous call; the next period starts from zero. */
    fun take(): Stalls {
        val stalls = Stalls(count, maxGapMs)
        count = 0
        maxGapMs = 0
        return stalls
    }

    companion object {
        /** About six frames at 60 fps: a gap anyone watching notices. */
        const val DEFAULT_THRESHOLD_MS = 100L
    }
}
