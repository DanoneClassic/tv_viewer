package dev.tvcast.platform

import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import dev.tvcast.protocol.DecoderInputSlots
import dev.tvcast.protocol.InputPlacement

/** The few codec calls a [DecoderSession] makes; [AndroidDecoderCodec] is the MediaCodec one. */
interface DecoderCodec {
    /** What the codec reports from its own thread. */
    interface Listener {
        fun onInputAvailable(index: Int)

        fun onError()
    }

    /** Configures the codec for [format]; [listener] hears from it from now on. */
    fun configure(format: DecoderFormat, listener: Listener)

    fun start()

    /** Queues [input] into input buffer [index]; false when it does not fit (the buffer is given back empty). */
    fun queue(index: Int, input: DecoderInput): Boolean

    fun stop()

    fun release()
}

/**
 * One configured and started codec: which input buffer each frame goes into is
 * [DecoderInputSlots]'s decision, so the frame that configured the codec waits for the codec's
 * first input buffer instead of being lost.
 *
 * Threads: [offer] and [close] run on the caller's thread (serialised by MediaCodecVideoSink), the
 * listener calls on the codec's callback thread; [slots] is shared under its own lock.
 */
class DecoderSession(private val codec: DecoderCodec, format: DecoderFormat) {
    private val slots = DecoderInputSlots()

    /** True once the codec reported an error; the owner then releases this session. */
    @Volatile
    var failed = false
        private set

    init {
        try {
            codec.configure(format, Callbacks())
            codec.start()
        } catch (e: Exception) {
            // A configured-but-unreleased codec holds a hardware decoder until the process dies.
            codec.release()
            throw e
        }
    }

    /** Queues [input] or holds it ([configuring] only); false when it is lost to the picture. */
    fun offer(input: DecoderInput, configuring: Boolean): Boolean =
        when (val placement = synchronized(slots) { slots.offer(input, configuring) }) {
            InputPlacement.Declined -> false
            InputPlacement.Held -> true
            is InputPlacement.Queue -> codec.queue(placement.index, placement.input)
        }

    fun close() {
        try {
            codec.stop()
        } catch (e: IllegalStateException) {
            // Already in the error state; release() still frees it.
        }
        codec.release()
    }

    private inner class Callbacks : DecoderCodec.Listener {
        override fun onInputAvailable(index: Int) {
            val held = synchronized(slots) { slots.onInputAvailable(index) } ?: return
            try {
                codec.queue(held.index, held.input)
            } catch (e: IllegalStateException) {
                failed = true
            }
        }

        override fun onError() {
            failed = true
        }
    }
}
