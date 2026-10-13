package dev.tvcast.transport

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** docs/protocol.md §2.4 pairing, with the PIN read off the "screen" (the session state) like a user would. */
class TcpControlServerPairingTest {

    private val fixture = ServerFixture()
    private val proofs = PairingVerifier(JcaHmacSha256())

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.helloAsNewSender(): ControlMessage.HelloAck {
        send(ControlMessage.Hello(1, "mac-new", "MacBook", null))
        return receive() as ControlMessage.HelloAck
    }

    @Test
    fun `an unknown sender is asked to pair and sees a nonce while the TV shows a PIN`() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()

            assertThat(ack.status).isEqualTo("pairing_required")
            assertThat(Nonce(ack.nonce!!).bytes()).hasSize(16)
            val showing = fixture.awaitState<SessionState.ShowingPin>()
            assertThat(showing.pin).matches("[0-9]{4}")
            assertThat(showing.senderName).isEqualTo("MacBook")
        }
    }

    @Test
    fun `the right PIN pairs the sender and the receiver remembers its token`() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin

            sender.send(ControlMessage.PairConfirm(proofs.proofFor(pin, Nonce(ack.nonce!!), "mac-new")))
            val result = sender.receive() as ControlMessage.PairResult

            assertThat(result.ok).isTrue()
            assertThat(result.attemptsLeft).isEqualTo(3)
            assertThat(result.pairingToken).isNotBlank()
            assertThat(fixture.trustStore.get("mac-new")).isEqualTo(result.pairingToken)
            assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-new")
        }
    }

    @Test
    fun `a wrong PIN costs one attempt and keeps the PIN on screen`() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin

            sender.send(ControlMessage.PairConfirm(proofs.proofFor(wrong(pin), Nonce(ack.nonce!!), "mac-new")))

            assertThat(sender.receive()).isEqualTo(ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 2))
            assertThat(fixture.server.state.value).isInstanceOf(SessionState.ShowingPin::class.java)
            assertThat(fixture.trustStore.get("mac-new")).isNull()
        }
    }

    @Test
    fun `three wrong PINs end pairing with BYE pairing_failed and a closed connection`() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin
            val wrongProof = proofs.proofFor(wrong(pin), Nonce(ack.nonce!!), "mac-new")

            repeat(3) { sender.send(ControlMessage.PairConfirm(wrongProof)) }

            assertThat(sender.receiveUntilClosed()).containsExactly(
                ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 2),
                ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 1),
                ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 0),
                ControlMessage.Bye("pairing_failed"),
            )
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `after a failed window the receiver refuses the next unknown sender without showing a PIN`() {
        failOneWindow()

        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-new", "MacBook", null))

            // docs/protocol.md §2.4 "Back-off": BYE pairing_failed and a close, no HELLO_ACK.
            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("pairing_failed"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `once the 30 s lock after a failed window has passed, an unknown sender may pair again`() {
        failOneWindow()
        fixture.clock.set(30_001)

        fixture.connect().use { sender ->
            assertThat(sender.helloAsNewSender().status).isEqualTo("pairing_required")
            fixture.awaitState<SessionState.ShowingPin>()
        }
    }

    @Test
    fun `wrong PINs of a sender that hung up still count on its next connection`() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin
            val wrongProof = proofs.proofFor(wrong(pin), Nonce(ack.nonce!!), "mac-new")
            repeat(2) { sender.send(ControlMessage.PairConfirm(wrongProof)) }
            repeat(2) { sender.receive() }
        }
        fixture.awaitState<SessionState.Advertising>()

        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin
            sender.send(ControlMessage.PairConfirm(proofs.proofFor(wrong(pin), Nonce(ack.nonce!!), "mac-new")))

            assertThat(sender.receiveUntilClosed()).containsExactly(
                ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 0),
                ControlMessage.Bye("pairing_failed"),
            )
        }
    }

    /** Spends a whole pairing window on wrong PINs, at the fixture clock's current time. */
    private fun failOneWindow() {
        fixture.connect().use { sender ->
            val ack = sender.helloAsNewSender()
            val pin = fixture.awaitState<SessionState.ShowingPin>().pin
            val wrongProof = proofs.proofFor(wrong(pin), Nonce(ack.nonce!!), "mac-new")
            repeat(3) { sender.send(ControlMessage.PairConfirm(wrongProof)) }
            assertThat(sender.receiveUntilClosed()).endsWith(ControlMessage.Bye("pairing_failed"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    private fun wrong(pin: String): String = ((pin.toInt() + 1) % 10_000).toString().padStart(4, '0')
}
