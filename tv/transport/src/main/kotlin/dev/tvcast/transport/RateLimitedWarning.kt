package dev.tvcast.transport

import dev.tvcast.domain.SessionLog

/**
 * [SessionLog.warn] for something that can happen on every frame: at most one line per
 * [intervalMs], which also says how many were held back since the previous line. Safe to call
 * from any thread.
 */
class RateLimitedWarning(
    private val log: SessionLog,
    private val clock: MonotonicClock,
    private val intervalMs: Long = DEFAULT_INTERVAL_MS,
) {
    private var lastWrittenAt: Long? = null
    private var suppressed = 0

    @Synchronized
    fun warn(line: String) {
        val now = clock.nowMs()
        val last = lastWrittenAt
        if (last != null && now - last < intervalMs) {
            suppressed++
            return
        }
        log.warn(if (suppressed == 0) line else "$line (+$suppressed suppressed)")
        lastWrittenAt = now
        suppressed = 0
    }

    companion object {
        const val DEFAULT_INTERVAL_MS = 250L
    }
}
