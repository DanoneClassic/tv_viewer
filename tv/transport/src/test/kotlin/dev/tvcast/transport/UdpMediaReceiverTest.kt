package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.transport.support.FakeClock
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetAddress
import java.util.concurrent.atomic.AtomicInteger

/** docs/protocol.md §3-4: UDP datagrams on the announced port become decodable frames for the decoder. */
class UdpMediaReceiverTest {
    private val sink = RecordingVideoSink(declined = setOf(20L))
    private val keyframeRequests = AtomicInteger()
    private val clock = FakeClock()
    private val receiver = UdpMediaReceiver(
        video = sink,
        onKeyframeRequest = { keyframeRequests.incrementAndGet() },
        address = InetAddress.getLoopbackAddress(),
        clock = clock,
    )
    private val config = StreamConfig(VideoConfig("h264", 1920, 1080, 60, 12_000_000), audio = null)

    @AfterEach
    fun tearDown() = receiver.stop()

    @Test
    fun `start opens an ephemeral UDP port and starts the decoder for the stream's video`() {
        val port = receiver.start(config)

        assertThat(port).isPositive()
        assertThat(sink.started).containsExactly(config.video)
    }

    @Test
    fun `a keyframe sent to the port reaches the decoder`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true, payload = byteArrayOf(7, 8, 9))

            eventually { sink.taken.isNotEmpty() }
            assertThat(sink.taken.single().data).containsExactly(7, 8, 9)
        }
    }

    @Test
    fun `fragments are reassembled into one frame`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true, index = 0, count = 2, payload = byteArrayOf(1, 2))
            sender.frame(1, keyframe = true, index = 1, count = 2, payload = byteArrayOf(3))

            eventually { sink.taken.isNotEmpty() }
            assertThat(sink.taken.single().data).containsExactly(1, 2, 3)
        }
    }

    @Test
    fun `P-frames before the first keyframe are not decoded and ask for a keyframe`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1)
            sender.frame(2, keyframe = true)

            eventually { sink.offered.isNotEmpty() }
            assertThat(sink.offered).containsExactly(2L)
            assertThat(keyframeRequests.get()).isEqualTo(1)
        }
    }

    @Test
    fun `a frame the decoder declines asks for a keyframe and holds back the frames after it`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(19, keyframe = true)
            sender.frame(20)
            sender.frame(21)
            sender.frame(22, keyframe = true)

            eventually { 22L in sink.offered }
            assertThat(sink.offered).containsExactly(19L, 20L, 22L)
            assertThat(keyframeRequests.get()).isEqualTo(1)
        }
    }

    @Test
    fun `datagrams that are not media packets are ignored`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.send(byteArrayOf(1, 2, 3))
            sender.frame(1, keyframe = true)

            eventually { sink.taken.isNotEmpty() }
            assertThat(sink.offered).containsExactly(1L)
        }
    }

    @Test
    fun `a full-size 1200-byte datagram arrives whole, also after a short one`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.send(byteArrayOf(1))
            sender.frame(1, keyframe = true, payload = ByteArray(1184) { it.toByte() })

            eventually { sink.taken.isNotEmpty() }
            assertThat(sink.taken.single().data).hasSize(1184)
        }
    }
}
