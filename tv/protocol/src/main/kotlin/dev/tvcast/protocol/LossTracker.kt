package dev.tvcast.protocol

/**
 * Per-stream loss accounting over the u16 packet `sequence`
 * (docs/protocol.md §4 rule 4). `lost` counts sequence numbers skipped as the
 * highest sequence seen advances; a reordered packet that later fills part of
 * a gap is counted as received but does not undo the loss already counted.
 *
 * Not thread-safe: owned by the single receive-loop thread or coroutine,
 * with no external synchronisation.
 */
class LossTracker {
    var received: Long = 0
        private set
    var lost: Long = 0
        private set
    var highestSequence: Int? = null
        private set

    fun onPacket(sequence: Int) {
        received++
        val highest = highestSequence
        if (highest == null) {
            highestSequence = sequence
            return
        }
        // Up to 32768 behind (a duplicate is 0 behind) is an in-window
        // reorder; anything further behind is really a step forward past the
        // u16 wrap.
        if (u16Distance(from = sequence, to = highest) <= REORDER_WINDOW) return
        lost += u16Distance(from = highest, to = sequence) - 1
        highestSequence = sequence
    }

    private companion object {
        const val REORDER_WINDOW = 32768
        const val U16_MASK = 0xFFFF

        fun u16Distance(from: Int, to: Int): Int = (to - from) and U16_MASK
    }
}
