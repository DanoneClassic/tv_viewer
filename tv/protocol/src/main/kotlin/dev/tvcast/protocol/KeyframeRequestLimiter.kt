package dev.tvcast.protocol

/**
 * Rate limit for KEYFRAME_REQUEST (docs/protocol.md §4 rule 3): at most one
 * request per [minIntervalMs], measured from the last request actually sent.
 * The interval is inclusive (`now - lastRequest >= minIntervalMs` allows).
 * Time is passed in by the caller (monotonic milliseconds), never read here.
 *
 * Not thread-safe: owned by the single receive-loop thread or coroutine,
 * with no external synchronisation.
 */
class KeyframeRequestLimiter(private val minIntervalMs: Long = DEFAULT_MIN_INTERVAL_MS) {
    private var lastRequestMs: Long? = null

    /** Returns true, and records the request, when one may be sent at [nowMs]. */
    fun tryAcquire(nowMs: Long): Boolean {
        val last = lastRequestMs
        if (last != null && nowMs - last < minIntervalMs) return false
        lastRequestMs = nowMs
        return true
    }

    companion object {
        const val DEFAULT_MIN_INTERVAL_MS = 250L
    }
}
