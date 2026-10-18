package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** The session's story for `adb logcat -s TvCast`: state transitions and the stream settings the sender asked for. */
class TcpControlServerSessionLogTest {

    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        media = RecordingMediaPipeline(port = 51_234),
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.stream() {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        send(
            ControlMessage.StreamStart(
                ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000),
                ControlMessage.AudioConfig("pcm", 48_000, 2),
            ),
        )
        receive()
        fixture.awaitState<SessionState.Streaming>()
    }

    @Test
    fun `every state change is one line`() {
        fixture.connect().use { sender ->
            sender.stream()

            assertThat(fixture.log.lines).contains(
                "session: Advertising -> Handshaking",
                "session: Handshaking -> Connected",
                "session: Connected -> Streaming",
            )
        }
    }

    @Test
    fun `an event that keeps the state logs no transition`() {
        fixture.connect().use { sender ->
            sender.stream()
            val before = fixture.log.lines.count { it.startsWith("session:") }

            sender.send(ControlMessage.Ping(1))
            sender.receive()

            assertThat(fixture.log.lines.count { it.startsWith("session:") }).isEqualTo(before)
        }
    }

    @Test
    fun `stream start logs video and audio settings`() {
        fixture.connect().use { sender ->
            sender.stream()

            assertThat(fixture.log.lines).contains(
                "stream start: video=h264 1920x1080@60fps 12000kbps audio=pcm 48000Hz 2ch",
            )
        }
    }

    @Test
    fun `stream start without audio says so`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            assertThat(fixture.log.lines).contains("stream start: video=h264 1280x720@30fps 4000kbps audio=none")
        }
    }

    @Test
    fun `stream reconfigure and stop are logged`() {
        fixture.connect().use { sender ->
            sender.stream()

            sender.send(ControlMessage.StreamReconfigure("h264", 1280, 720, 30, 4_000_000))
            fixture.awaitState { (it as? SessionState.Streaming)?.config?.video?.width == 1280 }
            sender.send(ControlMessage.StreamStop())
            fixture.awaitState<SessionState.Connected>()

            assertThat(fixture.log.lines).contains(
                "stream reconfigure: video=h264 1280x720@30fps 4000kbps",
                "stream stop",
            )
        }
    }

    @Test
    fun `only stream events write stream lines`() {
        fixture.connect().use { sender ->
            sender.stream()
            sender.send(ControlMessage.Ping(t = 5))
            sender.receive()

            assertThat(fixture.log.lines.filter { it.startsWith("stream") })
                .containsExactly("stream start: video=h264 1920x1080@60fps 12000kbps audio=pcm 48000Hz 2ch")
        }
    }
}
