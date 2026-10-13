package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.support.FakeClock
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetAddress
import java.util.concurrent.atomic.AtomicInteger

/** RECEIVER_REPORT counts (docs/protocol.md §2.2) and the receiver's notion of time (§4 rules 3 and 5). */
class UdpMediaReceiverReportTest {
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

    /** Reports taken until [received] packets were counted, added up (each report restarts at zero). */
    private fun reportsUntil(received: Long): VideoReport {
        var total = VideoReport(0, 0, 0)
        eventually {
            val next = checkNotNull(receiver.takeReport())
            total = VideoReport(total.received + next.received, total.lost + next.lost, total.lateFrames + next.lateFrames)
            total.received >= received
        }
        return total
    }

    @Test
    fun `there is no report while no stream is running`() {
        assertThat(receiver.takeReport()).isNull()
        receiver.start(config)
        receiver.stop()
        assertThat(receiver.takeReport()).isNull()
    }

    @Test
    fun `a report counts the video packets received and lost since the previous one`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            sender.frame(2)
            eventually { sink.taken.size == 2 }
            assertThat(receiver.takeReport()).isEqualTo(VideoReport(received = 2, lost = 0, lateFrames = 0))

            sender.frame(3)
            sender.send(byteArrayOf(9))
            eventually { sink.taken.size == 3 }
            assertThat(receiver.takeReport()).isEqualTo(VideoReport(received = 1, lost = 0, lateFrames = 0))
        }
    }

    @Test
    fun `there are no measurements while no stream is running`() {
        assertThat(receiver.takeMeasurements()).isNull()
        receiver.start(config)
        receiver.stop()
        assertThat(receiver.takeMeasurements()).isNull()
    }

    @Test
    fun `measurements cover the bytes received over the window by the receiver's clock`() {
        MediaSender(receiver.start(config)).use { sender ->
            clock.set(100)
            sender.frame(1, keyframe = true, payload = ByteArray(84))
            sender.frame(2, payload = ByteArray(184))
            eventually { sink.taken.size == 2 }

            clock.set(1_100)
            val measured = checkNotNull(receiver.takeMeasurements())

            assertThat(measured.bytes).isEqualTo(100L + 200L)
            assertThat(measured.windowMs).isEqualTo(1_000)
        }
    }

    @Test
    fun `the decoder reports its render times to the same timings the measurements read`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            eventually { sink.taken.size == 1 }

            val timings = checkNotNull(sink.renderTimings)
            timings.onQueued(presentationTimeUs = 1, arrivedAtMs = 0)
            timings.onRendered(presentationTimeUs = 1, nowMs = 6)
            clock.set(1_000)
            val measured = checkNotNull(receiver.takeMeasurements())

            assertThat(measured.renderedFrames).isEqualTo(1)
            assertThat(measured.decodeMs).isEqualTo(6)
        }
    }

    @Test
    fun `an incomplete frame goes stale by the receiver's clock`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            sender.frame(2, index = 0, count = 2)
            assertThat(reportsUntil(received = 2).lateFrames).isZero()

            clock.set(101)
            sender.frame(3, index = 0, count = 2)

            assertThat(reportsUntil(received = 1).lateFrames).isEqualTo(1)
        }
    }

    @Test
    fun `keyframe requests are rate-limited by the receiver's clock`() {
        MediaSender(receiver.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            sender.frame(3)
            eventually { keyframeRequests.get() == 1 }

            clock.set(250)
            sender.frame(4)

            eventually { keyframeRequests.get() == 2 }
        }
    }
}
