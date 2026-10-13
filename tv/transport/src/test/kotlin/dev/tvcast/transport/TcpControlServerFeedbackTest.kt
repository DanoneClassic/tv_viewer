package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * docs/protocol.md §4.3 and §4.8 on the wire: KEYFRAME_REQUEST and the once-a-second RECEIVER_REPORT
 * go out over the control connection, written by the session's own input loop like every other frame.
 */
class TcpControlServerFeedbackTest {

    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        media = RecordingMediaPipeline(port = 51_234),
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.connect() {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        fixture.awaitState<SessionState.Connected>()
    }

    private fun TestSender.stream() {
        connect()
        send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000), audio = null))
        receive()
        fixture.awaitState<SessionState.Streaming>()
    }

    /** Everything the receiver sends up to its PONG for a PING of ours: whatever was due has been sent by then. */
    private fun TestSender.sentBeforePong(): List<ControlMessage> {
        send(ControlMessage.Ping(t = 77))
        return generateSequence { receive() }.takeWhile { it != ControlMessage.Pong(t = 77) }.toList()
    }

    /** The tick at 1 s sends the receiver's PING and, when due, the report right behind it in the same batch. */
    private fun TestSender.awaitTickAt1s() {
        fixture.clock.set(1_000)
        while (receive() != ControlMessage.Ping(t = 1_000)) continue
    }

    @Test
    fun `a stream is reported on every second with the media counts`() {
        fixture.media.report = VideoReport(received = 120, lost = 3, lateFrames = 2)
        fixture.connect().use { sender ->
            sender.stream()

            sender.awaitTickAt1s()

            assertThat(sender.sentBeforePong()).contains(
                ControlMessage.ReceiverReport(received = 120, lost = 3, lateFrames = 2, jitterMs = 0, decodeMs = 0),
            )
        }
    }

    @Test
    fun `no report is sent when the media side has nothing to report`() {
        fixture.media.report = null
        fixture.connect().use { sender ->
            sender.stream()

            sender.awaitTickAt1s()

            assertThat(sender.sentBeforePong()).noneMatch { it is ControlMessage.ReceiverReport }
        }
    }

    @Test
    fun `no report is sent while connected without a stream`() {
        fixture.media.report = VideoReport(received = 1, lost = 0, lateFrames = 0)
        fixture.connect().use { sender ->
            sender.connect()

            sender.awaitTickAt1s()

            assertThat(sender.sentBeforePong()).noneMatch { it is ControlMessage.ReceiverReport }
        }
    }

    @Test
    fun `a keyframe request from the video path reaches the sender while streaming`() {
        fixture.connect().use { sender ->
            sender.stream()

            fixture.server.requestKeyframe()

            assertThat(sender.sentBeforePong()).containsExactly(ControlMessage.KeyframeRequest())
        }
    }

    @Test
    fun `a keyframe request with no stream running is not sent`() {
        fixture.connect().use { sender ->
            sender.connect()

            fixture.server.requestKeyframe()

            assertThat(sender.sentBeforePong()).isEmpty()
        }
    }

    @Test
    fun `a keyframe request after the server closed is ignored`() {
        fixture.close()

        fixture.server.requestKeyframe()
    }
}
