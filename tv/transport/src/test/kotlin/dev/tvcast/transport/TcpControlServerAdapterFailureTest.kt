package dev.tvcast.transport

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * An adapter (media, trust store) that throws must not take the server down: the affected session
 * ends with BYE protocol_error (the protocol has no "internal error" reason) and the next sender is
 * served as usual.
 */
class TcpControlServerAdapterFailureTest {

    private var fixture: ServerFixture? = null

    @AfterEach
    fun stop() {
        fixture?.close()
    }

    private fun serve(fixture: ServerFixture): ServerFixture = fixture.also { this.fixture = it }

    private fun TestSender.hello(id: String, token: String?) {
        send(ControlMessage.Hello(1, id, "MacBook", token))
    }

    private fun ServerFixture.assertStillServes() {
        connect().use { next ->
            next.hello("mac-a", "token-a")
            assertThat((next.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
        }
    }

    @Test
    fun `a media receiver that fails to start ends the session with BYE protocol_error`() {
        val fixture = serve(
            ServerFixture(
                trustStore = InMemoryTrustStore("mac-a" to "token-a"),
                media = RecordingMediaPipeline(failOnStart = true),
            ),
        )
        fixture.connect().use { sender ->
            sender.hello("mac-a", "token-a")
            sender.receive()

            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
        fixture.assertStillServes()
    }

    @Test
    fun `a media receiver that fails to stop after the sender hung up does not stop the server`() {
        val fixture = serve(
            ServerFixture(
                trustStore = InMemoryTrustStore("mac-a" to "token-a"),
                media = RecordingMediaPipeline(failOnStop = true),
            ),
        )
        fixture.connect().use { sender ->
            sender.hello("mac-a", "token-a")
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            sender.hangUp()

            fixture.awaitState<SessionState.Advertising>()
        }
        fixture.assertStillServes()
    }

    @Test
    fun `BYE from the sender while media stop fails still closes the socket with no reply`() {
        val fixture = serve(
            ServerFixture(
                trustStore = InMemoryTrustStore("mac-a" to "token-a"),
                media = RecordingMediaPipeline(failOnStop = true),
            ),
        )
        fixture.connect().use { sender ->
            sender.hello("mac-a", "token-a")
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            sender.send(ControlMessage.Bye("user"))

            // A BYE the receiver acted on is never answered; the failed StopMedia only ends the
            // session, so the receiver simply hangs up without another frame.
            assertThat(sender.receiveUntilClosed()).isEmpty()
            fixture.awaitState<SessionState.Advertising>()
        }
        fixture.assertStillServes()
    }

    @Test
    fun `STREAM_STOP that fails to stop media ends the session with BYE protocol_error`() {
        val fixture = serve(
            ServerFixture(
                trustStore = InMemoryTrustStore("mac-a" to "token-a"),
                media = RecordingMediaPipeline(failOnStop = true),
            ),
        )
        fixture.connect().use { sender ->
            sender.hello("mac-a", "token-a")
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            sender.send(ControlMessage.StreamStop())

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
        fixture.assertStillServes()
    }

    @Test
    fun `a trust store that fails to save ends pairing with BYE protocol_error`() {
        val fixture = serve(
            ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a", failOnPut = true)),
        )
        fixture.connect().use { sender ->
            sender.hello("mac-new", null)
            val nonce = Nonce((sender.receive() as ControlMessage.HelloAck).nonce!!)
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin

            sender.send(ControlMessage.PairConfirm(PairingVerifier(JcaHmacSha256()).proofFor(pin, nonce, "mac-new")))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
        fixture.assertStillServes()
    }
}
