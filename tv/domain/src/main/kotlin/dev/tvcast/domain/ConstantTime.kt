package dev.tvcast.domain

/**
 * Compares two byte arrays without an early exit, so the time taken does not reveal
 * how many leading bytes of a guessed pairing proof or token were correct
 * (docs/protocol.md §2.4 "constant-time comparison").
 *
 * Every byte of [a] is always visited; a length mismatch is folded into the
 * accumulated difference instead of returning immediately.
 */
fun constantTimeEquals(a: ByteArray, b: ByteArray): Boolean {
    var difference = a.size xor b.size
    for (i in a.indices) {
        val other = if (i < b.size) b[i].toInt() else 0
        difference = difference or (a[i].toInt() xor other)
    }
    return difference == 0
}
