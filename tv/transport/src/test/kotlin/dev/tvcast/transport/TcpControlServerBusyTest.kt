package dev.tvcast.transport

import dev.tvcast.domain.ReceiverSession.Companion.RECONNECT_GRACE_MILLIS
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * receiver_session.feature "a second sender still waiting when the grace has passed gets BYE busy",
 * over real sockets: the second sender is held until the (fake) clock passes the reconnect grace.
 */
class TcpControlServerBusyTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    /** The session has parked the second sender at time 0; the next tick after this turns it away. */
    private fun passTheGrace() {
        fixture.awaitParked()
        fixture.clock.set(RECONNECT_GRACE_MILLIS + 1)
    }

    @Test
    fun `a second sender gets BYE busy and is disconnected while the first stays connected`() {
        fixture.connect().use { a ->
            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            a.receive()
            fixture.awaitState<SessionState.Connected>()

            fixture.connect().use { b ->
                passTheGrace()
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
                passTheGrace()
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
                passTheGrace()
                assertThat(b.receiveUntilClosed()).containsExactly(ControlMessage.Bye("busy"))
            }
        }
    }
}
