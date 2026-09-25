package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** receiver_session.feature "the sender disconnecting from any active state returns to advertising". */
class TcpControlServerDisconnectTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a", "mac-b" to "token-b"))

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a connected sender hanging up frees the receiver for the next sender`() {
        fixture.connect().use { a ->
            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            a.receive()
            fixture.awaitState<SessionState.Connected>()

            a.hangUp()
            fixture.awaitState<SessionState.Advertising>()
        }

        fixture.connect().use { b ->
            b.send(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))

            assertThat((b.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
            assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-b")
        }
    }

    @Test
    fun `a sender hanging up while the PIN is shown takes the PIN off screen`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-new", "MacBook", null))
            sender.receive()
            fixture.awaitState<SessionState.ShowingPin>()

            sender.hangUp()

            assertThat(fixture.awaitState { it !is SessionState.ShowingPin }).isEqualTo(SessionState.Advertising)
        }
    }

    @Test
    fun `a sender that says BYE is disconnected`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()

            sender.send(ControlMessage.Bye("user"))

            assertThat(sender.receiveUntilClosed()).isEmpty()
            assertThat(fixture.server.state.value).isEqualTo(SessionState.Advertising)
        }
    }
}
