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
 * The input buffers one codec instance has handed back, and the one frame waiting for them.
 *
 * A codec hands its input buffers back asynchronously, and only some time after it started, so
 * the frame that configured it would find none free. That frame alone is held (a newer
 * configuring frame replaces it) and goes into the first buffer that comes back. Any other frame
 * with no free buffer is declined, never waited for: the caller is the UDP receive thread.
 *
 * Not thread-safe: the adapter serialises its two callers (receive thread and codec callbacks).
 */
class DecoderInputSlots {
    private val free = ArrayDeque<Int>()
    private var held: DecoderInput? = null

    fun offer(input: DecoderInput, configuring: Boolean): InputPlacement {
        free.removeFirstOrNull()?.let { return InputPlacement.Queue(it, input) }
        if (!configuring) return InputPlacement.Declined
        held = input
        return InputPlacement.Held
    }

    /** The codec handed back buffer [index]: the held frame to queue into it now, or null (kept free). */
    fun onInputAvailable(index: Int): InputPlacement.Queue? {
        val waiting = held ?: run {
            free.addLast(index)
            return null
        }
        held = null
        return InputPlacement.Queue(index, waiting)
    }
}
