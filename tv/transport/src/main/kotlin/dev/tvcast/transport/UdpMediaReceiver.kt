package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.VideoFrameSink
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
}

/**
 * Receives the UDP media of one stream (docs/protocol.md §3) and feeds decodable video frames to
 * [video]. Every decision is [VideoReceivePath]'s; this class only owns the socket and its thread.
 *
 * One dedicated thread blocks in `receive()` and runs each datagram straight through the path to
 * the decoder, so nothing queues up behind a slow consumer: [VideoSink.offer] must not block, and
 * neither may [onKeyframeRequest] (both run on that thread).
 *
 * [start] and [stop] are single-threaded: only one caller (the control server's input loop) may
 * use them, never concurrently. [takeReport] may be called from any thread.
 */
class UdpMediaReceiver(
    private val video: VideoSink,
    private val onKeyframeRequest: () -> Unit = {},
    private val port: Int = 0,
    private val address: InetAddress? = null,
    private val clock: MonotonicClock = SystemMonotonicClock(),
) : MediaPipeline {
    /** The stream being received, or null; written only by [start] and [stop]. */
    @Volatile
    private var running: Running? = null

    /** Opens the media port for a new stream (closing a running one first) and returns it. */
    override fun start(config: StreamConfig): Int {
        stop()
        val bound = DatagramSocket(InetSocketAddress(address, port))
        try {
            // A 1080p keyframe arrives as a burst of ~100 datagrams; give the kernel room to hold it.
            bound.receiveBufferSize = RECEIVE_BUFFER_BYTES
            video.start(config.video)
        } catch (e: Exception) {
            bound.close()
            throw e
        }
        val path = VideoReceivePath(DecoderSink())
        val receiveThread = thread(name = "tvcast-media-receive", isDaemon = true) { receiveLoop(bound, path) }
        running = Running(bound, receiveThread, path)
        return bound.localPort
    }

    /** Closes the port and waits for the receive thread, so the decoder is offered nothing after it stops. */
    override fun stop() {
        val stream = running ?: return
        running = null
        stream.socket.close()
        stream.receiveThread.join()
        video.stop()
    }

    /**
     * The RECEIVER_REPORT counts since the previous call (docs/protocol.md §2.2), or null when no
     * stream is running. Safe to call from any thread.
     */
    override fun takeReport(): VideoReport? {
        val stream = running ?: return null
        return synchronized(stream.path) { stream.path.takeReport() }
    }

    /**
     * A video surface appeared: asks for a keyframe at once (docs/protocol.md §4.9), as far as the
     * 250 ms limit allows. Safe to call from any thread; does nothing while no stream is running.
     */
    fun onSurfaceAvailable() {
        val stream = running ?: return
        val request = synchronized(stream.path) { stream.path.onSurfaceAvailable(clock.nowMs()) }
        if (request) requestKeyframe()
    }

    /** A decoder that throws (e.g. a codec error) loses that frame like any undecodable one; the loop goes on. */
    private fun offerToDecoder(frame: ReassembledFrame): Boolean = try {
        video.offer(frame)
    } catch (e: Exception) {
        false
    }

    private fun receiveLoop(socket: DatagramSocket, path: VideoReceivePath) {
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
            val keyframeRequest = synchronized(path) { path.onDatagram(datagram, clock.nowMs()) }
            if (keyframeRequest) requestKeyframe()
        }
    }

    /** A failing request (e.g. the control channel just closed) must not end the receive loop. */
    private fun requestKeyframe() {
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

    private class Running(val socket: DatagramSocket, val receiveThread: Thread, val path: VideoReceivePath)

    private companion object {
        const val RECEIVE_BUFFER_BYTES = 1 shl 20

        /** Larger than any valid datagram (1200 bytes), so an oversized one is not silently cut to size. */
        const val MAX_DATAGRAM = 2048
    }
}
