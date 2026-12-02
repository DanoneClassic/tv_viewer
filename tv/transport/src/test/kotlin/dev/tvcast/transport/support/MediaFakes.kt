package dev.tvcast.transport.support

import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.MediaPacket
import dev.tvcast.protocol.MediaPacketHeader
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.RenderTimings
import dev.tvcast.protocol.Stream
import dev.tvcast.transport.VideoSink
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.CopyOnWriteArrayList

/** Stands in for the decoder: records what it is asked to do; declines or throws on chosen frames. */
class RecordingVideoSink(
    private val declined: Set<Long> = emptySet(),
    private val throwing: Set<Long> = emptySet(),
    private val failOnStart: Boolean = false,
    private val failOnStop: Boolean = false,
) : VideoSink {
    /** Whether there is a surface to render to; declined frames are then not losses (docs/protocol.md §4.9). */
    @Volatile
    var surface = true

    override val canRender: Boolean get() = surface

    val started = CopyOnWriteArrayList<VideoConfig>()
    val offered = CopyOnWriteArrayList<Long>()
    val taken = CopyOnWriteArrayList<ReassembledFrame>()

    @Volatile
    var stops = 0
        private set

    /** What the receiver last asked the decoder to report its render times to (null: never asked). */
    @Volatile
    var renderTimings: RenderTimings? = null
        private set

    override fun setRenderTimings(timings: RenderTimings) {
        renderTimings = timings
    }

    override fun start(video: VideoConfig) {
        if (failOnStart) throw IllegalStateException("no decoder for this stream")
        started += video
    }

    override fun offer(frame: ReassembledFrame): Boolean {
        offered += frame.frameId
        if (!surface) return false
        if (frame.frameId in throwing) throw IllegalStateException("codec error")
        if (frame.frameId in declined) return false
        taken += frame
        return true
    }

    override fun stop() {
        stops++
        if (failOnStop) throw IllegalStateException("decoder already broken")
    }
}

/** Sends media datagrams to a receiver on 127.0.0.1, numbering video packets 0, 1, 2, … */
class MediaSender(private val port: Int) : AutoCloseable {
    private val socket = DatagramSocket(0, InetAddress.getLoopbackAddress())
    private var sequence = 0

    fun frame(
        frameId: Long,
        keyframe: Boolean = false,
        index: Int = 0,
        count: Int = 1,
        payload: ByteArray = byteArrayOf(frameId.toByte()),
    ) {
        val header = MediaPacketHeader(Stream.VIDEO, keyframe, keyframe, sequence++, frameId, frameId * 1500, index, count)
        send(MediaPacket(header, payload).encode())
    }

    fun send(datagram: ByteArray) {
        socket.send(DatagramPacket(datagram, datagram.size, InetAddress.getLoopbackAddress(), port))
    }

    override fun close() = socket.close()
}

/** One audio packet on the wire (docs/protocol.md §3.1, §3.3): 5 ms of PCM at sample index [timestamp]. */
fun audioDatagram(sequence: Int, timestamp: Long, pcm: ByteArray = ByteArray(960)): ByteArray {
    val header = MediaPacketHeader(Stream.AUDIO, false, false, sequence and 0xFFFF, sequence.toLong(), timestamp, 0, 1)
    return MediaPacket(header, pcm).encode()
}
