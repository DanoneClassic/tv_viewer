package dev.tvcast.platform

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import dev.tvcast.protocol.DecoderStep
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.VideoDecoderPolicy
import dev.tvcast.transport.VideoSink
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentLinkedQueue

/**
 * Thin `MediaCodec` binding for [VideoSink]: H.264 in, frames rendered to [setSurface]'s surface
 * the moment they are decoded (docs/protocol.md §4 rule 7). When to configure, reconfigure or skip
 * a frame, and with which csd and presentation time, is [VideoDecoderPolicy]'s decision.
 *
 * Never blocks the receive thread: a frame is queued only into an input buffer the codec has
 * already handed back; when none is free the frame is declined (the receiver then waits for a
 * keyframe), never waited for.
 *
 * Threads: [offer] runs on the UDP receive thread, [setSurface] on the main thread, codec callbacks
 * on a dedicated handler thread. [lock] serialises the first two; the callbacks never take it.
 */
class MediaCodecVideoSink : VideoSink {
    private val lock = Any()
    private var surface: Surface? = null
    private var policy: VideoDecoderPolicy? = null
    private var decoder: Decoder? = null
    private var callbackThread: HandlerThread? = null

    /** The surface the video is rendered to, or null when it went away (the decoder is released at once). */
    fun setSurface(surface: Surface?) = synchronized(lock) {
        release()
        this.surface = surface
    }

    override fun start(video: VideoConfig) = synchronized(lock) {
        release()
        policy = VideoDecoderPolicy(video.width, video.height)
        callbackThread = callbackThread ?: HandlerThread(CALLBACK_THREAD).apply { start() }
    }

    override fun offer(frame: ReassembledFrame): Boolean = synchronized(lock) {
        val policy = policy ?: return false
        if (surface == null) return false
        if (decoder?.failed == true) release()
        try {
            when (val step = policy.onFrame(frame)) {
                DecoderStep.Skip -> false
                is DecoderStep.Configure -> configure(step.format) && queue(step.input)
                is DecoderStep.Queue -> queue(step.input)
            }
        } catch (e: Exception) {
            // A codec that cannot be created (IOException) or broke (IllegalStateException, CodecException)
            // is done: release it, and the next config frame brings a new one.
            release()
            false
        }
    }

    override fun stop() = synchronized(lock) {
        release()
        policy = null
        callbackThread?.quitSafely()
        callbackThread = null
    }

    private fun configure(format: DecoderFormat): Boolean {
        val output = surface ?: return false
        val handler = Handler(checkNotNull(callbackThread).looper)
        decoder?.close()
        decoder = null
        decoder = Decoder(format, output, handler)
        return true
    }

    private fun queue(input: DecoderInput): Boolean = decoder?.queue(input) ?: false

    /** Releases the codec; the policy then waits for the next config frame. */
    private fun release() {
        decoder?.close()
        decoder = null
        policy?.onDecoderReleased()
    }

    /** One configured codec instance and the input buffers it has handed back. */
    private class Decoder(format: DecoderFormat, surface: Surface, handler: Handler) {
        private val codec = MediaCodec.createDecoderByType(MIME)
        private val freeInputs = ConcurrentLinkedQueue<Int>()

        @Volatile
        var failed = false
            private set

        init {
            codec.setCallback(Callbacks(), handler)
            codec.configure(mediaFormat(format), surface, null, 0)
            codec.start()
        }

        fun queue(input: DecoderInput): Boolean {
            val index = freeInputs.poll() ?: return false
            val buffer = codec.getInputBuffer(index)
            if (buffer == null || buffer.capacity() < input.data.size) {
                freeInputs.add(index)
                return false
            }
            buffer.clear()
            buffer.put(input.data)
            val flags = if (input.isKeyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
            codec.queueInputBuffer(index, 0, input.data.size, input.presentationTimeUs, flags)
            return true
        }

        fun close() {
            try {
                codec.stop()
            } catch (e: IllegalStateException) {
                // Already in the error state; release() below still frees it.
            }
            codec.release()
        }

        private inner class Callbacks : MediaCodec.Callback() {
            override fun onInputBufferAvailable(codec: MediaCodec, index: Int) {
                freeInputs.add(index)
            }

            override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
                try {
                    // Render now, not at the presentation time: latency first.
                    codec.releaseOutputBuffer(index, true)
                } catch (e: IllegalStateException) {
                    // The codec was released while this callback was in flight.
                }
            }

            override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) {
                failed = true
            }

            override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) = Unit
        }
    }

    private companion object {
        const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        const val CALLBACK_THREAD = "tvcast-video-decoder"
        const val REALTIME_PRIORITY = 0

        fun mediaFormat(format: DecoderFormat): MediaFormat =
            MediaFormat.createVideoFormat(MIME, format.width, format.height).apply {
                setByteBuffer("csd-0", ByteBuffer.wrap(format.config.sps))
                setByteBuffer("csd-1", ByteBuffer.wrap(format.config.pps))
                setInteger(MediaFormat.KEY_PRIORITY, REALTIME_PRIORITY)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            }
    }
}
