package dev.tvcast.protocol

import java.util.BitSet

/** RECEIVER_REPORT's packet counts (docs/protocol.md §2.2), since the previous report. */
data class LossReport(val received: Long, val lost: Long)

/**
 * Per-stream loss accounting over the u16 packet `sequence`
 * (docs/protocol.md §4 rule 4). `lost` counts sequence numbers skipped as the
 * highest sequence seen advances; a reordered packet that later fills part of
 * a gap is counted as received but does not undo the loss already counted.
 * A duplicate of a packet already received is not counted again.
 *
 * [received] and [lost] count since the last [takeReport]; the sequence
 * history survives a report, so a gap or a repeat that straddles two
 * reports is still recognised.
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

    /**
     * Which sequence numbers arrived, for the 32769 numbers up to [highestSequence] (the
     * reorder window). Every number is rewritten as the highest sequence passes it, so a bit
     * left over from the previous lap of the ring never makes a fresh packet look like a repeat.
     */
    private val seen = BitSet(SEQUENCE_SPACE)

    fun onPacket(sequence: Int) {
        val highest = highestSequence
        // Up to 32768 behind (a duplicate is 0 behind) is an in-window
        // reorder; anything further behind is really a step forward past the
        // u16 wrap.
        if (highest != null && u16Distance(from = sequence, to = highest) <= REORDER_WINDOW) {
            onReordered(sequence)
            return
        }
        highest?.let { skipTo(from = it, to = sequence) }
        highestSequence = sequence
        seen.set(sequence)
        received++
    }

    /** The counts since the previous report; the next report starts from zero. */
    fun takeReport(): LossReport {
        val report = LossReport(received, lost)
        received = 0
        lost = 0
        return report
    }

    private fun onReordered(sequence: Int) {
        if (seen[sequence]) return
        seen.set(sequence)
        received++
    }

    /** Counts the numbers strictly between [from] and [to] as lost and forgets any older arrival of them. */
    private fun skipTo(from: Int, to: Int) {
        val skipped = u16Distance(from = from, to = to) - 1
        lost += skipped
        val start = (from + 1) and U16_MASK
        val end = start + skipped
        seen.clear(start, minOf(end, SEQUENCE_SPACE))
        if (end > SEQUENCE_SPACE) seen.clear(0, end - SEQUENCE_SPACE)
    }

    private companion object {
        const val REORDER_WINDOW = 32768
        const val SEQUENCE_SPACE = 65536
        const val U16_MASK = 0xFFFF

        fun u16Distance(from: Int, to: Int): Int = (to - from) and U16_MASK
    }
}
