package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.transport.support.FakeClock
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingSessionLog
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetAddress

/** Every KEYFRAME_REQUEST leaves a debug line saying why, so a freeze can be read off logcat. */
class UdpMediaReceiverLogTest {
    private val sink = RecordingVideoSink(declined = setOf(20L))
    private val log = RecordingSessionLog()
    private val receiver = UdpMediaReceiver(
        video = sink,
        address = InetAddress.getLoopbackAddress(),
        clock = FakeClock(),
        log = log,
    )
    private val config = StreamConfig(VideoConfig("h264", 1920, 1080, 60, 12_000_000), audio = null)

    @AfterEach
    fun tearDown() = receiver.stop()

    @Test
    fun `a keyframe request after missing frames says loss`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1)
            sender.frame(2, keyframe = true)

            eventually { sink.offered.isNotEmpty() }
            assertThat(log.debugLines).containsExactly("keyframe request: loss")
        }
    }

    @Test
    fun `a keyframe request after the decoder declined a frame says declined`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(19, keyframe = true)
            sender.frame(20)
            sender.frame(21)
            sender.frame(22, keyframe = true)

            eventually { 22L in sink.offered }
            assertThat(log.debugLines).containsExactly("keyframe request: declined")
        }
    }

    @Test
    fun `a keyframe request for a new surface says surface`() {
        receiver.start(config)

        receiver.onSurfaceAvailable()

        assertThat(log.debugLines).containsExactly("keyframe request: surface")
    }

    @Test
    fun `a surface request the rate limit swallows logs nothing`() {
        receiver.start(config)

        receiver.onSurfaceAvailable()
        receiver.onSurfaceAvailable()

        assertThat(log.debugLines).hasSize(1)
    }
}
