package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.SessionLog
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.AudioReceivePath
import dev.tvcast.protocol.MediaPacket
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.RenderTimings
import dev.tvcast.protocol.Stream
import dev.tvcast.protocol.VideoFrameSink
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReceivePath
import dev.tvcast.protocol.VideoReport
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import kotlin.concurrent.thread

/** The video decoder as the media receiver drives it (:platform's MediaCodecVideoSink on the TV). */
interface VideoSink : VideoFrameSink {
    /** Gets ready for a stream of [video]; frames are offered from the receive thread afterwards. */
    fun start(video: VideoConfig)

    fun stop()

    /**
     * Where the decoder reports when it renders frames (`decodeMs`, docs/protocol.md §4.8); called
     * before [start]. A decoder that cannot tell ignores it.
     */
    fun setRenderTimings(timings: RenderTimings) = Unit
}

/**
 * Receives the UDP media of one stream (docs/protocol.md §3) and feeds decodable video frames to
 * [video] and, when the stream has audio this receiver plays, the audio to [audio]. Every decision
 * is [VideoReceivePath]'s or [AudioReceivePath]'s; this class only owns the socket and its thread
 * and routes each datagram by its stream, so audio (lost or not) never touches the video path,
 * its keyframe gate or its report (docs/protocol.md §4.8 counts video only).
 *
 * One dedicated thread blocks in `receive()` and runs each datagram straight through the path to
 * the decoder, so nothing queues up behind a slow consumer: [VideoSink.offer] must not block, and
 * neither may [onKeyframeRequest] (both run on that thread). Audio datagrams only go into the
 * stream's [AudioPlayoutBuffer]; the speaker's own playback thread takes them out.
 *
 * [start] and [stop] are single-threaded: only one caller (the control server's input loop) may
 * use them, never concurrently. [takeReport] may be called from any thread.
 */
class UdpMediaReceiver(
    private val video: VideoSink,
    private val audio: AudioSink? = null,
    private val onKeyframeRequest: () -> Unit = {},
    private val port: Int = 0,
    private val address: InetAddress? = null,
    private val clock: MonotonicClock = SystemMonotonicClock(),
    private val log: SessionLog = SessionLog.Silent,
) : MediaPipeline {
    /** The stream being received, or null; written only by [start] and [stop]. */
    @Volatile
    private var running: Running? = null

    /** Opens the media port for a new stream (closing a running one first) and returns it. */
    override fun start(config: StreamConfig): Int {
        stop()
        val bound = DatagramSocket(InetSocketAddress(address, port))
        val timings = RenderTimings()
        try {
            // A 1080p keyframe arrives as a burst of ~100 datagrams; give the kernel room to hold it.
            bound.receiveBufferSize = RECEIVE_BUFFER_BYTES
            video.setRenderTimings(timings)
            video.start(config.video)
        } catch (e: Exception) {
            bound.close()
            throw e
        }
        val playout = config.audio?.let(::startAudio)
        val path = VideoReceivePath(DecoderSink(), timings = timings)
        val receiveThread = thread(name = "tvcast-media-receive", isDaemon = true) { receiveLoop(bound, path, playout) }
        running = Running(bound, receiveThread, path, playout)
        return bound.localPort
    }

    /** Closes the port and waits for the receive thread, so the decoder is offered nothing after it stops. */
    override fun stop() {
        val stream = running ?: return
        running = null
        stream.socket.close()
        stream.receiveThread.join()
        try {
            video.stop()
        } finally {
            if (stream.playout != null) audio?.stop()
        }
    }

    /**
     * The jitter buffer for [config]'s audio, or null when there is none to play: no speaker, a
     * format other than docs/protocol.md §3.3's, or a speaker that cannot start. The video goes
     * on either way.
     */
    private fun startAudio(config: AudioConfig): AudioPlayoutBuffer? {
        val speaker = audio ?: return null
        if (!isPlayable(config)) return null
        val playout = AudioPlayoutBuffer()
        return try {
            speaker.start(config, playout)
            playout
        } catch (e: Exception) {
            null
        }
    }

    private fun isPlayable(config: AudioConfig): Boolean = config.codec == PCM &&
        config.sampleRate == AudioReceivePath.SAMPLE_RATE && config.channels == AudioReceivePath.CHANNELS

    /**
     * The RECEIVER_REPORT counts since the previous call (docs/protocol.md §2.2), or null when no
     * stream is running. Safe to call from any thread.
     */
    override fun takeReport(): VideoReport? {
        val stream = running ?: return null
        return synchronized(stream.path) { stream.path.takeReport() }
    }

    /**
     * The measurements over the period since the previous call (docs/protocol.md §4.8, §4.10), or
     * null when no stream is running. Safe to call from any thread.
     */
    override fun takeMeasurements(): VideoMeasurements? {
        val stream = running ?: return null
        return synchronized(stream.path) { stream.path.takeMeasurements(clock.nowMs()) }
    }

    /**
     * A video surface appeared: asks for a keyframe at once (docs/protocol.md §4.9), as far as the
     * 250 ms limit allows. Safe to call from any thread; does nothing while no stream is running.
     */
    fun onSurfaceAvailable() {
        val stream = running ?: return
        val request = synchronized(stream.path) { stream.path.onSurfaceAvailable(clock.nowMs()) }
        if (request) requestKeyframe("surface")
    }

    /** A decoder that throws (e.g. a codec error) loses that frame like any undecodable one; the loop goes on. */
    private fun offerToDecoder(frame: ReassembledFrame): Boolean = try {
        video.offer(frame)
    } catch (e: Exception) {
        false
    }.also { if (!it) declinedSinceRequest = true }

    /** Only the receive thread touches it: whether the decoder turned a frame away since the last request, for the log's reason. */
    private var declinedSinceRequest = false

    private fun receiveLoop(socket: DatagramSocket, path: VideoReceivePath, playout: AudioPlayoutBuffer?) {
        val buffer = ByteArray(MAX_DATAGRAM)
        val packet = DatagramPacket(buffer, buffer.size)
        while (true) {
            // Some DatagramSocket implementations shrink the packet to the last datagram's size.
            packet.length = buffer.size
            try {
                socket.receive(packet)
            } catch (e: IOException) {
                return
            }
            val datagram = buffer.copyOf(packet.length)
            if (MediaPacket.streamOf(datagram) == Stream.AUDIO) {
                playout?.offer(datagram)
                continue
            }
            val keyframeRequest = synchronized(path) { path.onDatagram(datagram, clock.nowMs()) }
            if (keyframeRequest) requestKeyframe(if (declinedSinceRequest) "declined" else "loss")
        }
    }

    /** A failing request (e.g. the control channel just closed) must not end the receive loop. */
    private fun requestKeyframe(reason: String) {
        declinedSinceRequest = false
        log.debug("keyframe request: $reason")
        try {
            onKeyframeRequest()
        } catch (e: Exception) {
            // Dropped like a lost datagram: the gate asks again at its limited rate.
        }
    }

    /** The decoder as the video path sees it: offering is guarded, whether there is a surface is the decoder's own word. */
    private inner class DecoderSink : VideoFrameSink {
        override val canRender: Boolean get() = video.canRender

        override fun offer(frame: ReassembledFrame): Boolean = offerToDecoder(frame)
    }

    private class Running(
        val socket: DatagramSocket,
        val receiveThread: Thread,
        val path: VideoReceivePath,
        val playout: AudioPlayoutBuffer?,
    )

    private companion object {
        const val RECEIVE_BUFFER_BYTES = 1 shl 20
        const val PCM = "pcm"

        /** Larger than any valid datagram (1200 bytes), so an oversized one is not silently cut to size. */
        const val MAX_DATAGRAM = 2048
    }
}
