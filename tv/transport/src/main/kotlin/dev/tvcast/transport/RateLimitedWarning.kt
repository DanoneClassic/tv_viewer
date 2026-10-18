package dev.tvcast.transport

import dev.tvcast.domain.SessionLog

/** Stub for the red step. */
class RateLimitedWarning(private val log: SessionLog, private val clock: MonotonicClock, private val intervalMs: Long = 250) {
    fun warn(line: String) = Unit
}
