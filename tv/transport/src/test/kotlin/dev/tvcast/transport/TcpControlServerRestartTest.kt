package dev.tvcast.transport

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * docs/architecture.md "Resilience (T7.3)": the app closes the server when it leaves the
 * foreground and starts the same server again when it comes back, so what the server keeps
 * receiver-wide (the ADR-006 pairing back-off, the flows the screen observes) survives the pause.
 */
class TcpControlServerRestartTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
    private val proofs = PairingVerifier(JcaHmacSha256())

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a closed server serves a returning sender again once it is started again`() {
        fixture.close()

        fixture.restart()

        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            assertThat((sender.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
            fixture.awaitState<SessionState.Connected>()
        }
    }

    @Test
    fun `the pairing back-off survives the server being closed and started again`() {
        failOneWindow()
        fixture.close()

        fixture.restart()

        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-new", "MacBook", null))
            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("pairing_failed"))
        }
    }

    @Test
    fun `a restarted server still passes the video path's keyframe requests to the sender`() {
        fixture.close()
        fixture.restart()

        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            fixture.server.requestKeyframe()

            assertThat(sender.receiveSkippingKeepalive()).isInstanceOf(ControlMessage.KeyframeRequest::class.java)
        }
    }

    private fun TestSender.receiveSkippingKeepalive(): ControlMessage =
        generateSequence { receive() }.first { it !is ControlMessage.Ping && it !is ControlMessage.ReceiverReport }

    /** Spends a whole pairing window on wrong PINs. */
    private fun failOneWindow() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-new", "MacBook", null))
            val ack = sender.receive() as ControlMessage.HelloAck
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin
            val wrongPin = ((pin.toInt() + 1) % 10_000).toString().padStart(4, '0')
            val wrongProof = proofs.proofFor(wrongPin, Nonce(ack.nonce!!), "mac-new")
            repeat(3) { sender.send(ControlMessage.PairConfirm(wrongProof)) }
            assertThat(sender.receiveUntilClosed()).endsWith(ControlMessage.Bye("pairing_failed"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }
}
