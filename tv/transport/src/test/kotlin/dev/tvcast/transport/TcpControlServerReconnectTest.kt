package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ManualTicker
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * A Mac that stops and reconnects at once: its BYE (or FIN) and its new connection race inside
 * the receiver, on two threads. The new connection can be accepted before the old one's goodbye
 * has been read, although the peer sent the goodbye first; it must then not be refused as busy.
 * Scripted channels fix that losing order: the newcomer is queued before the goodbye.
 */
class TcpControlServerReconnectTest {

    private val ticker = ManualTicker()
    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a", "mac-b" to "token-b"),
        ticker = ticker,
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun connectedSender(): ScriptedChannel {
        val a = ScriptedChannel()
        fixture.server.attach(a)
        a.deliver(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        fixture.awaitState<SessionState.Connected>()
        return a
    }

    @Test
    fun `a sender that connects while the previous one says BYE is served once the BYE is read`() {
        val a = connectedSender()
        val b = ScriptedChannel()
        fixture.server.attach(b)

        a.deliver(ControlMessage.Bye("user"))

        assertServed(b)
    }

    @Test
    fun `a sender that connects while the previous one hangs up is served once the hang-up is read`() {
        val a = connectedSender()
        val b = ScriptedChannel()
        fixture.server.attach(b)

        a.hangUp()

        assertServed(b)
    }

    /** What a real Mac does: HELLO right after connecting, while the TV still serves its old session. */
    @Test
    fun `a HELLO sent while waiting is answered once the previous sender has left`() {
        fixture.connect().use { a ->
            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            a.receive()
            fixture.awaitState<SessionState.Connected>()

            fixture.connect().use { b ->
                b.send(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))
                fixture.awaitParked()

                a.send(ControlMessage.Bye("user"))

                assertThat((b.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
                assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-b")
            }
        }
    }

    private fun assertServed(b: ScriptedChannel) {
        fixture.awaitState { it !is SessionState.Connected }
        assertThat(b.sent).describedAs("frames sent to the newcomer").isEmpty()
        assertThat(b.closed).describedAs("newcomer closed").isFalse()

        b.deliver(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))
        eventually { b.sent.isNotEmpty() }
        assertThat((b.sent.single() as ControlMessage.HelloAck).status).isEqualTo("ok")
        assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-b")
        assertThat(b.closed).isFalse()
    }
}
