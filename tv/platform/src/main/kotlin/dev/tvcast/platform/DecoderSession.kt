package dev.tvcast.platform

import dev.tvcast.domain.SessionLog
import dev.tvcast.domain.VideoSize
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import dev.tvcast.protocol.DecoderInputSlots
import dev.tvcast.protocol.InputPlacement
import dev.tvcast.protocol.RenderTimings
import dev.tvcast.transport.MonotonicClock
import dev.tvcast.transport.RateLimitedWarning
import dev.tvcast.transport.SystemMonotonicClock

/** The few codec calls a [DecoderSession] makes; [AndroidDecoderCodec] is the MediaCodec one. */
interface DecoderCodec {
    /** The decoder component in use (MediaCodec.getName()), for the log. */
    val name: String get() = "unknown"

    /** What the codec reports from its own thread. */
    interface Listener {
        fun onInputAvailable(index: Int)

        fun onError()

        /** The codec released the output buffer of the frame queued with [presentationTimeUs] for render. */
        fun onOutputReleased(presentationTimeUs: Long) = Unit

        /** The codec's output pictures are now of [format] (first decoded frame, or a resolution change). */
        fun onOutputFormat(format: DecodedFormat) = Unit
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
 * [DecoderInputSlots]'s decision, so frames that find no free input buffer (the configuring one,
 * or a burst) wait for the codec's next buffers instead of being lost.
 *
 * Threads: [offer] and [close] run on the caller's thread (serialised by MediaCodecVideoSink), the
 * listener calls on the codec's callback thread; [slots] is shared under its own lock.
 */
class DecoderSession(
    private val codec: DecoderCodec,
    format: DecoderFormat,
    /** Told when each frame goes in and comes out, for `decodeMs` (docs/protocol.md §4.8); null measures nothing. */
    private val timings: RenderTimings? = null,
    private val clock: MonotonicClock = SystemMonotonicClock(),
    /** Told the visible size of the decoded picture whenever the codec reports it (T8.2); called on the codec's thread. */
    private val onVideoSize: (VideoSize) -> Unit = {},
    private val log: SessionLog = SessionLog.Silent,
) {
    private val slots = DecoderInputSlots()
    private val declined = RateLimitedWarning(log, clock)

    /** Read once: a released MediaCodec throws on getName(), and the log still needs it after release. */
    private val name = codec.name

    /** Guarded by [slots]: the codec's callback thread reads it. */
    private var closed = false

    /** True once the codec reported an error; the owner then releases this session. */
    @Volatile
    var failed = false
        private set

    init {
        try {
            codec.configure(format, Callbacks())
            codec.start()
            log.record("decoder: configured $name ${format.width}x${format.height} sps=${format.config.sps.size}B pps=${format.config.pps.size}B")
        } catch (e: Exception) {
            log.warn("decoder: configure failed $name: ${e.message}")
            // A configured-but-unreleased codec holds a hardware decoder until the process dies.
            codec.release()
            throw e
        }
    }

    /**
     * A waiting frame never reached the codec (it did not fit, or the codec threw), so the frames
     * behind it were dropped; the next [offer] reports the loss, unless it is a keyframe, which
     * heals the chain by itself. Guarded by [slots].
     */
    private var chainBroken = false

    /**
     * Queues [input] or holds it until an input buffer comes back; false when it is lost to the
     * picture, or when it is a P-frame and a frame waiting before it was (the caller then waits
     * for a keyframe). A keyframe is never turned away for an earlier loss: it needs no reference.
     */
    fun offer(input: DecoderInput, configuring: Boolean): Boolean =
        when (val placement = synchronized(slots) { place(input, configuring) }) {
            InputPlacement.Declined -> false
            InputPlacement.Held -> true
            is InputPlacement.Queue -> queue(placement)
        }.also { if (!it) declined.warn("decoder: declined frame") }

    private fun place(input: DecoderInput, configuring: Boolean): InputPlacement {
        val reportLoss = chainBroken && !input.isKeyframe
        chainBroken = false
        return if (reportLoss) InputPlacement.Declined else slots.offer(input, configuring)
    }

    /** Releases the codec; a second call does nothing (a released MediaCodec throws on every call). */
    fun close() {
        synchronized(slots) {
            if (closed) return
            closed = true
            slots.dropWaiting()
        }
        try {
            codec.stop()
        } catch (e: IllegalStateException) {
            // Already in the error state; release() still frees it.
        }
        codec.release()
        log.record("decoder: released $name")
    }

    /** Noted before queueing: the codec may release the output before queue() has returned. */
    private fun queue(placement: InputPlacement.Queue): Boolean {
        timings?.onQueued(placement.input.presentationTimeUs, placement.input.arrivedAtMs)
        return codec.queue(placement.index, placement.input)
    }

    private inner class Callbacks : DecoderCodec.Listener {
        override fun onOutputReleased(presentationTimeUs: Long) {
            timings?.onRendered(presentationTimeUs, clock.nowMs())
        }

        override fun onInputAvailable(index: Int) {
            // A late callback from a released codec must not take a frame out of the slots.
            val waiting = synchronized(slots) { if (closed) null else slots.onInputAvailable(index) } ?: return
            try {
                if (queue(waiting)) return
                breakChain()
                declined.warn("decoder: declined frame")
            } catch (e: IllegalStateException) {
                // The session is failed and about to be released; its own warning says why.
                breakChain()
                failed = true
                log.warn("decoder: queue failed $name")
            }
        }

        private fun breakChain() = synchronized(slots) {
            slots.dropWaiting()
            chainBroken = true
        }

        override fun onOutputFormat(format: DecodedFormat) = onVideoSize(format.visibleSize())

        override fun onError() {
            failed = true
            log.warn("decoder: error $name")
        }
    }
}
