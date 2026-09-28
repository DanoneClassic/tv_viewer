package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** Frames still in flight from a sender the server already dropped must not act on the next session. */
class TcpControlServerStaleInputTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    @Test
    fun `a frame from a dropped sender is ignored by the next sender's session`() {
        val a = ScriptedChannel()
        fixture.server.attach(a)
        a.deliver(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        fixture.awaitState<SessionState.Connected>()
        a.deliver(ControlMessage.Bye("user"))
        eventually { a.closed }
        val b = ScriptedChannel()
        fixture.server.attach(b)
        fixture.awaitState<SessionState.Handshaking>()

        a.deliver(ControlMessage.Ping(5))
        b.deliver(ControlMessage.Ping(6))

        eventually { ControlMessage.Pong(6) in b.sent }
        assertThat(b.sent).containsExactly(ControlMessage.Pong(6))
        assertThat(fixture.server.state.value).isInstanceOf(SessionState.Handshaking::class.java)
    }
}
