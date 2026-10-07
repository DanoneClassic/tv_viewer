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
 * A sender that connects while another one is active waits a grace period for the active one to
 * leave (see [TcpControlServerReconnectTest]); one still there after it is a real second sender.
 */
class TcpControlServerNewcomerGraceTest {

    private val ticker = ManualTicker()
    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a", "mac-b" to "token-b"),
        ticker = ticker,
        newcomerGraceMs = GRACE_MS,
    )

    @AfterEach
    fun stop() = fixture.close()

    private val a = ScriptedChannel()
    private var pings = 0L

    private fun connectedSender() {
        fixture.server.attach(a)
        a.deliver(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        fixture.awaitState<SessionState.Connected>()
    }

    /** Attaches a newcomer and returns once the loop has taken it: a's PING queues behind it. */
    private fun newcomer(): ScriptedChannel {
        val b = ScriptedChannel()
        fixture.server.attach(b)
        settle()
        return b
    }

    /** Returns once the loop has handled everything queued so far, ticks included (they go first). */
    private fun settle() {
        val ping = ++pings
        a.deliver(ControlMessage.Ping(ping))
        eventually { ControlMessage.Pong(ping) in a.sent }
    }

    @Test
    fun `a newcomer is not refused before the grace has passed`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(GRACE_MS - 1)
        ticker.tick()
        settle()

        assertThat(b.sent).isEmpty()
        assertThat(b.closed).isFalse()
    }

    @Test
    fun `a newcomer still waiting when the grace has passed gets BYE busy and the first sender stays`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(GRACE_MS)
        ticker.tick()

        eventually { b.closed }
        assertThat(b.sent).containsExactly(ControlMessage.Bye("busy"))
        assertThat(fixture.server.state.value).isInstanceOf(SessionState.Connected::class.java)
        a.deliver(ControlMessage.Ping(70))
        eventually { ControlMessage.Pong(70) in a.sent }
    }

    @Test
    fun `the grace is counted from when the newcomer connected`() {
        connectedSender()
        fixture.clock.set(1_000)
        val b = newcomer()

        fixture.clock.set(1_000 + GRACE_MS - 1)
        ticker.tick()
        settle()

        assertThat(b.closed).isFalse()
    }

    @Test
    fun `only one newcomer waits and a further sender is refused at once`() {
        connectedSender()
        val b = newcomer()
        val c = ScriptedChannel()

        fixture.server.attach(c)

        eventually { c.closed }
        assertThat(c.sent).containsExactly(ControlMessage.Bye("busy"))
        assertThat(b.closed).isFalse()
    }

    @Test
    fun `a tick that times the active sender out lets the waiting newcomer in`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(HEARTBEAT_TIMEOUT_MS + GRACE_MS)
        ticker.tick()

        fixture.awaitState<SessionState.Handshaking>()
        assertThat(b.sent).doesNotContain(ControlMessage.Bye("busy"))
        assertThat(b.closed).isFalse()
    }

    @Test
    fun `a newcomer still waiting when the server closes is hung up on`() {
        connectedSender()
        val b = newcomer()

        fixture.close()

        assertThat(b.closed).isTrue()
        assertThat(b.sent).isEmpty()
    }

    private companion object {
        const val GRACE_MS = 300L

        /** docs/protocol.md §2.3: no frame for 3 s and the peer is gone. */
        const val HEARTBEAT_TIMEOUT_MS = 3_000L
    }
}
