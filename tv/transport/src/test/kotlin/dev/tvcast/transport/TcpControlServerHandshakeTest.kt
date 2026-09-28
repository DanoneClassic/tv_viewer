package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** docs/protocol.md §2.3 handshake over a real loopback socket. */
class TcpControlServerHandshakeTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-1" to "known-token"))

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a returning sender with a known token gets HELLO_ACK ok and the session is connected`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-1", "MacBook", "known-token"))

            val ack = sender.receive() as ControlMessage.HelloAck

            assertThat(ack.status).isEqualTo("ok")
            assertThat(ack.nonce).isNull()
            assertThat(ack.deviceId).isEqualTo("tv-1")
            assertThat(ack.deviceName).isEqualTo("Living Room")
            assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-1")
        }
    }

    @Test
    fun `a sender speaking another protocol version is refused and disconnected`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(2, "mac-1", "MacBook", "known-token"))

            val messages = sender.receiveUntilClosed()

            assertThat(messages.map { (it as? ControlMessage.HelloAck)?.status ?: it })
                .containsExactly("version_mismatch", ControlMessage.Bye("version_mismatch"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `a PING before HELLO is answered with a PONG echoing t`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Ping(12_345))

            assertThat(sender.receive()).isEqualTo(ControlMessage.Pong(12_345))
            assertThat(fixture.server.state.value).isInstanceOf(SessionState.Handshaking::class.java)
        }
    }

    @Test
    fun `a message type the receiver does not know, sent before HELLO, ends the session with BYE protocol_error`() {
        fixture.connect().use { sender ->
            sender.sendRaw(unknownFrame())

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `a message type the receiver does not know is ignored once connected`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-1", "MacBook", "known-token"))
            sender.receive()

            sender.sendRaw(unknownFrame())
            sender.send(ControlMessage.Ping(7))

            assertThat(sender.receive()).isEqualTo(ControlMessage.Pong(7))
            assertThat(fixture.server.state.value).isInstanceOf(SessionState.Connected::class.java)
        }
    }

    /** Type 0x55 is not in docs/protocol.md §2.2; its payload is still a well-formed JSON object. */
    private fun unknownFrame(): ByteArray = byteArrayOf(0, 0, 0, 3, 0x55, '{'.code.toByte(), '}'.code.toByte())

    @Test
    fun `the session starts out advertising`() {
        assertThat(fixture.server.state.value).isEqualTo(SessionState.Advertising)
    }
}
