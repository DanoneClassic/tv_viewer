package dev.tvcast.transport

import dev.tvcast.domain.SessionState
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

/** Once per report period the session log gets one line with the numbers that went to the sender. */
class TcpControlServerReportLogTest {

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

    private fun TestSender.tickAt(ms: Long) {
        fixture.clock.set(ms)
        while (receive() != ControlMessage.Ping(t = ms)) continue
    }

    private fun reportLines() = fixture.log.lines.filter { it.startsWith("report:") }

    @Test
    fun `a report period logs counts, jitter, decode time, fps and bitrate`() {
        fixture.media.report = VideoReport(received = 97, lost = 3, lateFrames = 2)
        fixture.media.measurements = VideoMeasurements(
            jitterMs = 7, decodeMs = 4, renderedFrames = 30, bytes = 1_500_000, windowMs = 1_000, stalls = 1, maxFrameGapMs = 180,
        )
        fixture.connect().use { sender ->
            sender.stream()

            sender.tickAt(1_000)

            eventually { reportLines().isNotEmpty() }
            assertThat(reportLines()).containsExactly(
                "report: rx=97 lost=3 late=2 jitter=7ms decode=4ms fps=30 kbps=12000 stalls=1 maxGap=180ms",
            )
        }
    }

    @Test
    fun `an unmeasured window logs zero rates`() {
        fixture.media.report = VideoReport(received = 0, lost = 0, lateFrames = 0)
        fixture.connect().use { sender ->
            sender.stream()

            sender.tickAt(1_000)

            eventually { reportLines().isNotEmpty() }
            assertThat(reportLines().single()).isEqualTo(
                "report: rx=0 lost=0 late=0 jitter=0ms decode=0ms fps=0 kbps=0 stalls=0 maxGap=0ms",
            )
        }
    }
}
