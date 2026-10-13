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

/** docs/protocol.md §4.9 with the real UDP receiver: no surface means no requests; a new surface asks at once. */
class UdpMediaReceiverSurfaceTest {
    private val sink = RecordingVideoSink()
    private val clock = FakeClock()
    private val keyframeRequests = AtomicInteger()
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
    fun `a surface appearing during a stream asks for a keyframe at once`() {
        receiver.start(config)

        receiver.onSurfaceAvailable()

        assertThat(keyframeRequests.get()).isEqualTo(1)
    }

    @Test
    fun `a surface appearing with no stream running asks for nothing`() {
        receiver.onSurfaceAvailable()

        assertThat(keyframeRequests.get()).isZero()
    }

    @Test
    fun `a surface appearing twice within 250 ms asks once`() {
        receiver.start(config)

        receiver.onSurfaceAvailable()
        clock.set(249)
        receiver.onSurfaceAvailable()

        assertThat(keyframeRequests.get()).isEqualTo(1)
    }

    @Test
    fun `frames declined for lack of a surface are not losses and ask for nothing`() {
        sink.surface = false
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            sender.frame(3)
            sender.frame(4, keyframe = true)
            var received = 0L
            eventually {
                received += checkNotNull(receiver.takeReport()).received
                received >= 3
            }
        }

        assertThat(keyframeRequests.get()).isZero()
    }
}
