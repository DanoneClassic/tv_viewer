package dev.tvcast.domain

/**
 * The receiver-wide pairing back-off (docs/protocol.md §2.4 "Back-off", ADR-006). It is one value
 * for the whole receiver, not per sender (`senderId` is chosen by the sender), and it outlives every
 * session: [ReceiverSession.transition] takes the current one and hands the next one back in
 * [Transition.backoff].
 *
 * - [wrongProofs]: wrong proofs carried over from windows that ended early; the next window starts
 *   with only the [attemptsLeft]. Every 3rd wrong proof is a failure and clears it.
 * - [failures]: consecutive failures, the last at [lastFailureAt]; they lock new windows.
 * - [lastWrongProofAt]: both counts are forgotten once it is more than 1 h old.
 *
 * Like the session's other limits, "exactly at the limit" is still within it: the lock lasts up to
 * and including its last millisecond, and a wrong proof exactly 1 h old still counts.
 */
data class PairingBackoff(
    val wrongProofs: Int = 0,
    val failures: Int = 0,
    val lastFailureAt: Long = 0,
    val lastWrongProofAt: Long = 0,
) {
    /** The attempts a pairing window opened now starts with. */
    val attemptsLeft: Int get() = ATTEMPTS - wrongProofs

    /** This back-off as of [now]: forgotten once the last wrong proof is more than 1 h old. */
    fun asOf(now: Long): PairingBackoff = if (now - lastWrongProofAt > RESET_AFTER_MS) PairingBackoff() else this

    /** True while no new pairing window may open. */
    fun isLocked(now: Long): Boolean = failures > 0 && now - lastFailureAt <= lockMs()

    /** How long new pairing windows stay refused as of [now], for "try again in N s"; 0 when not locked. */
    fun lockRemainingMs(now: Long): Long = if (isLocked(now)) lockMs() - (now - lastFailureAt) else 0

    /** A wrong proof at [now] that still leaves the window an attempt. */
    fun wrongProof(now: Long): PairingBackoff = copy(wrongProofs = wrongProofs + 1, lastWrongProofAt = now)

    /** The wrong proof at [now] that used up the last attempt: a failure, and the carried count starts over. */
    fun failed(now: Long): PairingBackoff =
        PairingBackoff(failures = failures + 1, lastFailureAt = now, lastWrongProofAt = now)

    /** min(30 s · 2^(n−1), 15 min); the exponent is capped first so the shift never overflows. */
    private fun lockMs(): Long = minOf(BASE_LOCK_MS shl minOf(failures - 1, MAX_DOUBLINGS), MAX_LOCK_MS)

    companion object {
        /** docs/protocol.md §2.4: 3 attempts, now counted across windows. */
        const val ATTEMPTS = 3

        private const val BASE_LOCK_MS = 30_000L
        private const val MAX_LOCK_MS = 15 * 60_000L

        /** 30 s · 2^5 = 16 min is already past the cap. */
        private const val MAX_DOUBLINGS = 5
        private const val RESET_AFTER_MS = 60 * 60_000L
    }
}
