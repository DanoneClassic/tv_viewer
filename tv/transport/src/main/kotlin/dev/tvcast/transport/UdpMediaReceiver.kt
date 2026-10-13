package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.VideoFrameSink
import dev.tvcast.protocol.VideoReceivePath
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
 */
class UdpMediaReceiver(
    private val video: VideoSink,
    private val onKeyframeRequest: () -> Unit = {},
    private val port: Int = 0,
    private val address: InetAddress? = null,
    private val clock: MonotonicClock = SystemMonotonicClock(),
) : MediaPipeline {
    @Volatile
    private var socket: DatagramSocket? = null

    @Volatile
    private var receiveThread: Thread? = null

    /** Opens the media port for a new stream (closing a running one first) and returns it. */
    override fun start(config: StreamConfig): Int {
        stop()
        val bound = DatagramSocket(InetSocketAddress(address, port))
        socket = bound
        video.start(config.video)
        val path = VideoReceivePath(::offerToDecoder)
        receiveThread = thread(name = "tvcast-media-receive", isDaemon = true) { receiveLoop(bound, path) }
        return bound.localPort
    }

    /** Closes the port and waits for the receive thread, so the decoder is offered nothing after it stops. */
    override fun stop() {
        val running = socket ?: return
        running.close()
        receiveThread?.join()
        socket = null
        receiveThread = null
        video.stop()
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
            if (path.onDatagram(buffer.copyOf(packet.length), clock.nowMs())) onKeyframeRequest()
        }
    }

    private companion object {
        /** Larger than any valid datagram (1200 bytes), so an oversized one is not silently cut to size. */
        const val MAX_DATAGRAM = 2048
    }
}
