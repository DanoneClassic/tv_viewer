package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamMetrics
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * docs/protocol.md §4.10: each RECEIVER_REPORT period also publishes a metrics snapshot for the debug
 * HUD, with the round trip measured from the receiver's own PING and the sender's PONG.
 */
class TcpControlServerMetricsTest {

    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        media = RecordingMediaPipeline(port = 51_234),
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.stream() {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        fixture.awaitState<SessionState.Connected>()
        send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000), audio = null))
        receive()
        fixture.awaitState<SessionState.Streaming>()
    }

    /** Moves the clock to [ms] and waits for the receiver's PING of that tick; the report, if due, follows it. */
    private fun TestSender.tickAt(ms: Long) {
        fixture.clock.set(ms)
        while (receive() != ControlMessage.Ping(t = ms)) continue
    }

    /** Everything the receiver sends up to its PONG for a PING of ours. */
    private fun TestSender.sentBeforePong(): List<ControlMessage> {
        send(ControlMessage.Ping(t = 77))
        return generateSequence { receive() }.takeWhile { it != ControlMessage.Pong(t = 77) }.toList()
    }

    private val measured = VideoMeasurements(jitterMs = 7, decodeMs = 4, renderedFrames = 60, bytes = 1_500_000, windowMs = 1_000)

    @Test
    fun `there are no metrics before the first report`() {
        assertThat(fixture.server.metrics.value).isNull()
    }

    @Test
    fun `a report period publishes the metrics of that period`() {
        fixture.media.report = VideoReport(received = 97, lost = 3, lateFrames = 0)
        fixture.media.measurements = measured
        fixture.connect().use { sender ->
            sender.stream()

            sender.tickAt(1_000)
            sender.sentBeforePong()

            eventually { fixture.server.metrics.value != null }
            assertThat(fixture.server.metrics.value).isEqualTo(
                StreamMetrics(
                    rttMs = null,
                    decodeMs = 4,
                    jitterMs = 7,
                    fps = 60.0,
                    bitrateMbps = 12.0,
                    lossPercent = 3.0,
                    frameAgeMs = null,
                ),
            )
        }
    }

    @Test
    fun `the round trip is measured from our PING and the sender's PONG`() {
        fixture.media.report = VideoReport(received = 100, lost = 0, lateFrames = 0)
        fixture.media.measurements = measured
        fixture.connect().use { sender ->
            sender.stream()
            sender.tickAt(1_000)
            fixture.clock.set(1_010)
            sender.send(ControlMessage.Pong(t = 1_000))
            sender.sentBeforePong()

            sender.tickAt(2_000)
            sender.sentBeforePong()

            eventually { fixture.server.metrics.value?.rttMs == 10L }
            assertThat(fixture.server.metrics.value?.frameAgeMs).isEqualTo(9)
        }
    }

    @Test
    fun `the report on the wire carries the measured jitter and decode time`() {
        fixture.media.report = VideoReport(received = 120, lost = 3, lateFrames = 2)
        fixture.media.measurements = measured
        fixture.connect().use { sender ->
            sender.stream()

            sender.tickAt(1_000)

            assertThat(sender.sentBeforePong()).contains(
                ControlMessage.ReceiverReport(received = 120, lost = 3, lateFrames = 2, jitterMs = 7, decodeMs = 4),
            )
        }
    }

    @Test
    fun `a media side with nothing to report publishes no metrics`() {
        fixture.media.report = null
        fixture.connect().use { sender ->
            sender.stream()

            sender.tickAt(1_000)
            sender.sentBeforePong()

            assertThat(fixture.server.metrics.value).isNull()
        }
    }

    @Test
    fun `the metrics go away when the stream stops`() {
        fixture.media.report = VideoReport(received = 100, lost = 0, lateFrames = 0)
        fixture.connect().use { sender ->
            sender.stream()
            sender.tickAt(1_000)
            sender.sentBeforePong()
            eventually { fixture.server.metrics.value != null }

            sender.send(ControlMessage.StreamStop())

            eventually { fixture.server.metrics.value == null }
        }
    }

    @Test
    fun `the metrics go away when the sender disconnects`() {
        fixture.media.report = VideoReport(received = 100, lost = 0, lateFrames = 0)
        fixture.connect().use { sender ->
            sender.stream()
            sender.tickAt(1_000)
            sender.sentBeforePong()
            eventually { fixture.server.metrics.value != null }
        }

        eventually { fixture.server.metrics.value == null }
    }
}
