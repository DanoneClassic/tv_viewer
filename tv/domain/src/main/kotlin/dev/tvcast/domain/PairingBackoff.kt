package dev.tvcast.domain

/**
 * The receiver-wide back-off after failed pairing windows (docs/protocol.md §2.4 "Back-off",
 * ADR-006): [failures] consecutive windows ran out of attempts, the last one at [lastFailureAt]
 * (monotonic ms). It is one value for the whole receiver, not per sender (`senderId` is chosen by
 * the sender), and it outlives every session: [ReceiverSession.transition] takes the current one and
 * hands the next one back in [Transition.backoff].
 *
 * Like the session's other limits, "exactly at the limit" is still within it: the lock lasts up to
 * and including its last millisecond, and a failure exactly 1 h old still counts.
 */
data class PairingBackoff(val failures: Int = 0, val lastFailureAt: Long = 0) {

    /** This back-off as of [now]: forgotten once the last failure is more than 1 h old. */
    fun asOf(now: Long): PairingBackoff = if (now - lastFailureAt > RESET_AFTER_MS) PairingBackoff() else this

    /** True while no new pairing window may open. */
    fun isLocked(now: Long): Boolean = failures > 0 && now - lastFailureAt <= lockMs()

    /** Another window ran out of its attempts at [now]. */
    fun failed(now: Long): PairingBackoff = PairingBackoff(failures + 1, lastFailureAt = now)

    /** min(30 s · 2^(n−1), 15 min); the exponent is capped first so the shift never overflows. */
    private fun lockMs(): Long = minOf(BASE_LOCK_MS shl minOf(failures - 1, MAX_DOUBLINGS), MAX_LOCK_MS)

    private companion object {
        const val BASE_LOCK_MS = 30_000L
        const val MAX_LOCK_MS = 15 * 60_000L

        /** 30 s · 2^5 = 16 min is already past the cap. */
        const val MAX_DOUBLINGS = 5
        const val RESET_AFTER_MS = 60 * 60_000L
    }
}
