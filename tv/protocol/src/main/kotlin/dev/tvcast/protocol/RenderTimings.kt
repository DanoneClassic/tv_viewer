package dev.tvcast.protocol

/** What was rendered in one report period: how many frames, and their mean receive-to-render time (`decodeMs`). */
data class RenderedPeriod(val frames: Long, val decodeMs: Long)

/**
 * `decodeMs` (docs/protocol.md §4.8): the time from a frame's last fragment arriving to its output
 * buffer being released for render. The two ends are seen on different threads (the frame is queued
 * from the receive thread, its output is released on the codec's callback thread), so every method
 * is synchronised. Frames are matched by presentation time, which the decoder carries through.
 *
 * Bounded: when the decoder never releases a frame (a flush, a dropped output) the oldest queued
 * frames are forgotten once more than [capacity] wait.
 */
class RenderTimings(private val capacity: Int = DEFAULT_CAPACITY) {
    private val lock = Any()
    private val queued = LinkedHashMap<Long, Long>()
    private var frames = 0L
    private var totalMs = 0L

    /** A frame that arrived at [arrivedAtMs] went into the decoder with [presentationTimeUs]. */
    fun onQueued(presentationTimeUs: Long, arrivedAtMs: Long) = synchronized(lock) {
        queued[presentationTimeUs] = arrivedAtMs
        if (queued.size > capacity) queued.remove(queued.keys.first())
    }

    /** The decoder released the frame with [presentationTimeUs] for render at [nowMs]. */
    fun onRendered(presentationTimeUs: Long, nowMs: Long) = synchronized(lock) {
        val arrivedAtMs = queued.remove(presentationTimeUs) ?: return@synchronized
        frames++
        totalMs += nowMs - arrivedAtMs
    }

    /** The frames rendered since the previous call and their mean time, rounded half up; the next period starts from zero. */
    fun take(): RenderedPeriod = synchronized(lock) {
        val period = RenderedPeriod(frames, if (frames == 0L) 0 else (2 * totalMs + frames) / (2 * frames))
        frames = 0
        totalMs = 0
        period
    }

    private companion object {
        const val DEFAULT_CAPACITY = 64
    }
}
