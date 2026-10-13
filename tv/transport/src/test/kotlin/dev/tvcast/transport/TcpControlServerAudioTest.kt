package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingAudioSink
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetAddress

/** docs/protocol.md §2.2-2.3 end to end: the speaker plays exactly while a stream with audio runs. */
class TcpControlServerAudioTest {
    private val speaker = RecordingAudioSink()
    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        pipeline = UdpMediaReceiver(video = RecordingVideoSink(), audio = speaker, address = InetAddress.getLoopbackAddress()),
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.streamWithAudio() {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        send(
            ControlMessage.StreamStart(
                ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000),
                ControlMessage.AudioConfig("pcm", 48_000, 2),
            ),
        )
        receive() as ControlMessage.StreamStarted
        fixture.awaitState<SessionState.Streaming>()
    }

    @Test
    fun `STREAM_START with audio starts the speaker for that audio`() {
        fixture.connect().use { sender ->
            sender.streamWithAudio()

            assertThat(speaker.started).containsExactly(AudioConfig("pcm", 48_000, 2))
        }
    }

    @Test
    fun `STREAM_STOP stops the speaker`() {
        fixture.connect().use { sender ->
            sender.streamWithAudio()

            sender.send(ControlMessage.StreamStop())

            fixture.awaitState<SessionState.Connected>()
            assertThat(speaker.stops).isEqualTo(1)
        }
    }

    @Test
    fun `the sender hanging up stops the speaker`() {
        fixture.connect().use { sender ->
            sender.streamWithAudio()

            sender.hangUp()

            fixture.awaitState<SessionState.Advertising>()
            assertThat(speaker.stops).isEqualTo(1)
        }
    }
}
