package dev.tvcast.platform

import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import dev.tvcast.domain.SessionLog
import dev.tvcast.domain.VideoConfig
import dev.tvcast.domain.VideoSize
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderStep
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.RenderTimings
import dev.tvcast.protocol.VideoDecoderPolicy
import dev.tvcast.transport.VideoSink
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * The video decoder for [VideoSink]: H.264 in, frames rendered to [setSurface]'s surface the
 * moment they are decoded. When to configure, reconfigure or skip a frame is
 * [VideoDecoderPolicy]'s decision; which input buffer a frame goes into (and holding frames in a
 * short FIFO until the codec has one) is [DecoderSession]'s.
 *
 * Never blocks the receive thread: a frame with no free input buffer waits in that FIFO without
 * the thread waiting; only a frame overflowing it is declined.
 *
 * Threads: [offer] runs on the UDP receive thread, [setSurface] on the main thread, codec callbacks
 * on a dedicated handler thread. [lock] serialises the first two; the callbacks never take it.
 */
class MediaCodecVideoSink(private val log: SessionLog = SessionLog.Silent) : VideoSink {
    private val lock = Any()

    @Volatile
    private var surface: Surface? = null
    private var policy: VideoDecoderPolicy? = null
    private var session: DecoderSession? = null
    private var callbackThread: HandlerThread? = null
    private var timings: RenderTimings? = null

    private val decodedSize = MutableStateFlow<VideoSize?>(null)

    /**
     * The visible size of the pictures being decoded (T8.2, padding cropped off), null until the
     * decoder of the current stream has said; every stream starts again from null.
     */
    val videoSize: StateFlow<VideoSize?> = decodedSize.asStateFlow()

    /** The surface the video is rendered to, or null when it went away (the decoder is released at once). */
    fun setSurface(surface: Surface?) = synchronized(lock) {
        release()
        this.surface = surface
    }

    override fun setRenderTimings(timings: RenderTimings) = synchronized(lock) {
        this.timings = timings
    }

    /** Read from the receive thread without [lock]: a stale answer only delays the next decision by one datagram. */
    override val canRender: Boolean get() = surface != null

    override fun start(video: VideoConfig) = synchronized(lock) {
        release()
        decodedSize.value = null
        policy = VideoDecoderPolicy(video.width, video.height)
        callbackThread = callbackThread ?: HandlerThread(CALLBACK_THREAD).apply { start() }
    }

    override fun offer(frame: ReassembledFrame): Boolean = synchronized(lock) {
        val policy = policy ?: return false
        if (surface == null) return false
        if (session?.failed == true) release()
        try {
            when (val step = policy.onFrame(frame)) {
                DecoderStep.Skip -> false
                is DecoderStep.Configure -> configure(step.format).offer(step.input, configuring = true)
                is DecoderStep.Queue -> session?.offer(step.input, configuring = false) ?: false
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
        decodedSize.value = null
        policy = null
        callbackThread?.quitSafely()
        callbackThread = null
    }

    private fun configure(format: DecoderFormat): DecoderSession {
        session?.close()
        session = null
        val codec = AndroidDecoderCodec(checkNotNull(surface), Handler(checkNotNull(callbackThread).looper))
        return DecoderSession(codec, format, timings, onVideoSize = { decodedSize.value = it }, log = log).also { session = it }
    }

    /** Releases the codec; the policy then waits for the next config frame. */
    private fun release() {
        session?.close()
        session = null
        policy?.onDecoderReleased()
    }

    private companion object {
        const val CALLBACK_THREAD = "tvcast-video-decoder"
    }
}
