package dev.tvcast.protocol

/** Where one frame goes in the decoder. */
sealed interface InputPlacement {
    /** Copy [input] into the codec's input buffer [index] and queue it now. */
    data class Queue(val index: Int, val input: DecoderInput) : InputPlacement

    /** Accepted: it is queued as soon as the codec hands back an input buffer. */
    data object Held : InputPlacement

    /** No buffer is free: the frame is lost to the picture (the receiver then waits for a keyframe). */
    data object Declined : InputPlacement
}

/**
 * The input buffers one codec instance has handed back, and the frames waiting for them.
 *
 * A codec hands its input buffers back asynchronously: only some time after it started, and a
 * burst of frames (a screen change on the Mac) can briefly use them all. Declining a frame then
 * would break the P-frame chain and cost a keyframe, so a frame with no free buffer waits in a
 * FIFO and goes into the next buffer that comes back. Nothing is ever waited for: the caller is
 * the UDP receive thread. A configuring frame clears the FIFO, since nothing older may be queued
 * after it.
 *
 * The FIFO is bounded by [capacity]: a frame that would overflow it is declined and the FIFO
 * emptied, because dropping one middle P-frame and queueing the rest would decode garbage; the
 * receiver then waits for a keyframe, as for any lost frame.
 *
 * Not thread-safe: the adapter serialises its two callers (receive thread and codec callbacks).
 */
class DecoderInputSlots(
    /** Frames that may wait for a buffer; the default 8 is about 133 ms at 60 fps. */
    private val capacity: Int = DEFAULT_CAPACITY,
) {
    private val free = ArrayDeque<Int>()
    private val pending = ArrayDeque<DecoderInput>()

    fun offer(input: DecoderInput, configuring: Boolean): InputPlacement {
        free.removeFirstOrNull()?.let { return InputPlacement.Queue(it, input) }
        if (configuring) pending.clear()
        if (pending.size >= capacity) {
            pending.clear()
            return InputPlacement.Declined
        }
        pending.addLast(input)
        return InputPlacement.Held
    }

    /** The codec handed back buffer [index]: the oldest waiting frame to queue into it now, or null (kept free). */
    fun onInputAvailable(index: Int): InputPlacement.Queue? {
        val waiting = pending.removeFirstOrNull() ?: run {
            free.addLast(index)
            return null
        }
        return InputPlacement.Queue(index, waiting)
    }

    /** Forgets every waiting frame: one never reached the codec, so those behind it would decode garbage. */
    fun dropWaiting() = pending.clear()

    private companion object {
        const val DEFAULT_CAPACITY = 8
    }
}
