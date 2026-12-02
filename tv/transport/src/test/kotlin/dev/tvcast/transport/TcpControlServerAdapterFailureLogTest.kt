package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** A failing adapter ends the session with protocol_error; the log must say which one and why. */
class TcpControlServerAdapterFailureLogTest {

    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        media = RecordingMediaPipeline(failOnStart = true),
    )

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a media start that throws is logged with its exception`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000), null))
            fixture.awaitState<SessionState.Advertising>()

            assertThat(fixture.log.lines).contains("adapter failed: MediaStartFailed: java.lang.IllegalStateException: no decoder")
        }
    }
}
