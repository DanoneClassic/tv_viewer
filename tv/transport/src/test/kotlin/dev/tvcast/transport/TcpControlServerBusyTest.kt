package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** receiver_session.feature "a second sender while one is already connected or streaming gets BYE busy". */
class TcpControlServerBusyTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a second sender gets BYE busy and is disconnected while the first stays connected`() {
        fixture.connect().use { a ->
            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            a.receive()
            fixture.awaitState<SessionState.Connected>()

            fixture.connect().use { b ->
                assertThat(b.receiveUntilClosed()).containsExactly(ControlMessage.Bye("busy"))
            }

            assertThat(fixture.server.state.value).isInstanceOf(SessionState.Connected::class.java)
            a.send(ControlMessage.Ping(7))
            assertThat(a.receive()).isEqualTo(ControlMessage.Pong(7))
        }
    }

    @Test
    fun `a second sender is refused even before the first has said HELLO`() {
        fixture.connect().use { a ->
            fixture.awaitState<SessionState.Handshaking>()

            fixture.connect().use { b ->
                assertThat(b.receiveUntilClosed()).containsExactly(ControlMessage.Bye("busy"))
            }

            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            assertThat((a.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
        }
    }

    /**
     * A real Mac sends HELLO the moment it connects. The refused connection is never read, so
     * closing it with that HELLO still unread must not turn into a reset that swallows BYE busy.
     */
    @Test
    fun `a second sender that says HELLO at once still gets BYE busy`() {
        fixture.connect().use { a ->
            fixture.awaitState<SessionState.Handshaking>()

            fixture.connect().use { b ->
                b.send(ControlMessage.Hello(1, "mac-b", "MacBook B", null))
                assertThat(b.receiveUntilClosed()).containsExactly(ControlMessage.Bye("busy"))
            }
        }
    }
}
