package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** docs/protocol.md §2.3: STREAM_START → STREAM_STARTED{mediaPort}; STREAM_STOP / hang-up release the media side. */
class TcpControlServerStreamingTest {

    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        media = RecordingMediaPipeline(port = 51_234),
    )

    @AfterEach
    fun stop() = fixture.close()

    private val streamStart = ControlMessage.StreamStart(
        ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000),
        ControlMessage.AudioConfig("pcm", 48_000, 2),
    )

    private fun TestSender.connectAndStream() {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        send(streamStart)
    }

    /** STREAM_STARTED is on the wire before the state flips to streaming, so wait for both. */
    private fun TestSender.awaitStreaming() {
        receive()
        fixture.awaitState<SessionState.Streaming>()
    }

    @Test
    fun `STREAM_START opens the media receiver and announces its port`() {
        fixture.connect().use { sender ->
            sender.connectAndStream()

            assertThat(sender.receive()).isEqualTo(ControlMessage.StreamStarted(mediaPort = 51_234))
            assertThat(fixture.media.started).containsExactly(
                StreamConfig(VideoConfig("h264", 1920, 1080, 60, 12_000_000), AudioConfig("pcm", 48_000, 2)),
            )
            assertThat(fixture.awaitState<SessionState.Streaming>().senderId).isEqualTo("mac-a")
        }
    }

    @Test
    fun `STREAM_STOP stops the media receiver and keeps the session`() {
        fixture.connect().use { sender ->
            sender.connectAndStream()
            sender.awaitStreaming()

            sender.send(ControlMessage.StreamStop())

            fixture.awaitState<SessionState.Connected>()
            assertThat(fixture.media.stops).isEqualTo(1)
        }
    }

    @Test
    fun `STREAM_RECONFIGURE while streaming switches the session to the new video settings`() {
        fixture.connect().use { sender ->
            sender.connectAndStream()
            sender.awaitStreaming()

            sender.send(ControlMessage.StreamReconfigure("h264", 1280, 720, 30, 4_000_000))

            val reconfigured = fixture.awaitState { (it as? SessionState.Streaming)?.config?.video?.width == 1280 }
            assertThat((reconfigured as SessionState.Streaming).config).isEqualTo(
                StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), AudioConfig("pcm", 48_000, 2)),
            )
        }
    }

    @Test
    fun `hanging up while streaming stops the media receiver`() {
        fixture.connect().use { sender ->
            sender.connectAndStream()
            sender.awaitStreaming()

            sender.hangUp()

            fixture.awaitState<SessionState.Advertising>()
            assertThat(fixture.media.stops).isEqualTo(1)
        }
    }
}
