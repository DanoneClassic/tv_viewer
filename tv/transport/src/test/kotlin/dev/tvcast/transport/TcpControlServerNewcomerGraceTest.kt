package dev.tvcast.transport

import dev.tvcast.domain.ReceiverSession.Companion.RECONNECT_GRACE_MILLIS
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ManualTicker
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.RepeatedTest
import org.junit.jupiter.api.Test

/**
 * receiver_session.feature, reconnect grace, through the server: the session decides when a
 * waiting sender is let in, turned away or dropped; the server only holds its connection (its first
 * frame read, to tell whether it is the active sender back, docs/protocol.md §2.3 T8.8, nothing else)
 * and carries those decisions out on the right connection. See also [TcpControlServerReconnectTest].
 */
class TcpControlServerNewcomerGraceTest {

    private val ticker = ManualTicker()
    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a", "mac-b" to "token-b"),
        ticker = ticker,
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
    fun `a newcomer is not refused while the grace lasts`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(RECONNECT_GRACE_MILLIS)
        ticker.tick()
        settle()

        assertThat(b.sent).isEmpty()
        assertThat(b.closed).isFalse()
    }

    /**
     * T8.8 replaced "not read from at all": the first frame is read, but neither it nor anything
     * after it reaches the session before the newcomer is let in; then they do, in order.
     */
    @Test
    fun `what a newcomer sends while it waits is answered only once it is let in, first frame first`() {
        connectedSender()
        val b = newcomer()
        b.deliver(ControlMessage.Ping(5))
        val second = Thread { b.deliver(ControlMessage.Ping(6)) }.apply { start() }
        settle()
        assertThat(b.sent).isEmpty()

        a.deliver(ControlMessage.Bye("user"))

        eventually { b.sent.size == 2 }
        assertThat(b.sent).containsExactly(ControlMessage.Pong(5), ControlMessage.Pong(6))
        second.join()
    }

    /** Its hang-up is not observable while it waits, so the test gives the reader a moment to see it. */
    @RepeatedTest(5)
    fun `a newcomer that sends one frame and hangs up while it waits has that frame answered, then is gone`() {
        connectedSender()
        val b = newcomer()
        b.deliver(ControlMessage.Ping(5))
        b.hangUp()
        Thread.sleep(HANG_UP_SEEN_MS)
        settle()

        a.deliver(ControlMessage.Bye("user"))

        eventually { ControlMessage.Pong(5) in b.sent }
        fixture.awaitState<SessionState.Advertising>()
    }

    @Test
    fun `a newcomer's HELLO from another sender is not answered while it waits`() {
        connectedSender()
        val b = newcomer()

        b.deliver(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))
        settle()

        assertThat(b.sent).isEmpty()
        assertThat((fixture.server.state.value as SessionState.Connected).senderId).isEqualTo("mac-a")
    }

    @Test
    fun `a newcomer still waiting when the grace has passed gets BYE busy and the first sender stays`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(RECONNECT_GRACE_MILLIS + 1)
        ticker.tick()

        eventually { b.closed }
        assertThat(b.sent).containsExactly(ControlMessage.Bye("busy"))
        assertThat(fixture.server.state.value).isInstanceOf(SessionState.Connected::class.java)
        a.deliver(ControlMessage.Ping(70))
        eventually { ControlMessage.Pong(70) in a.sent }
        assertThat(a.closed).isFalse()
    }

    @Test
    fun `the grace is counted from when the newcomer connected`() {
        connectedSender()
        fixture.clock.set(1_000)
        val b = newcomer()

        fixture.clock.set(1_000 + RECONNECT_GRACE_MILLIS)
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
        assertThat(c.readFrom).isFalse()
        assertThat(b.closed).isFalse()
        assertThat(b.sent).isEmpty()
    }

    @Test
    fun `a tick that times the active sender out lets the waiting newcomer in`() {
        connectedSender()
        val b = newcomer()

        fixture.clock.set(HEARTBEAT_TIMEOUT_MS + 1)
        ticker.tick()

        fixture.awaitState<SessionState.Handshaking>()
        eventually { a.closed }
        assertThat(b.sent).doesNotContain(ControlMessage.Bye("busy"))
        assertThat(b.closed).isFalse()
        b.deliver(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))
        assertThat(fixture.awaitState<SessionState.Connected>().senderId).isEqualTo("mac-b")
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
        /** docs/protocol.md §2.3: no frame for 3 s and the peer is gone. */
        const val HEARTBEAT_TIMEOUT_MS = 3_000L

        const val HANG_UP_SEEN_MS = 50L
    }
}
