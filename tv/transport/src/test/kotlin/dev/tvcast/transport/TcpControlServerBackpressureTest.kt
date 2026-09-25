package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.ManualTicker
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * The input loop can be busy for a while (a slow adapter; here the fake clock holds it). Input
 * that piles up meanwhile must neither delay a due timeout nor be buffered without bound.
 */
class TcpControlServerBackpressureTest {

    private val ticker = ManualTicker()
    private val fixture = ServerFixture(ticker = ticker)

    @AfterEach
    fun stop() {
        fixture.clock.release()
        fixture.close()
    }

    @Test
    fun `a due tick is served before input that queued up while the loop was busy`() {
        val sender = ScriptedChannel()
        fixture.server.attach(sender)
        fixture.awaitState<SessionState.Handshaking>()
        fixture.clock.hold()
        sender.deliver(ControlMessage.Ping(1))
        eventually { fixture.clock.holding }
        (2L..6L).forEach { sender.deliver(ControlMessage.Ping(it)) }
        fixture.clock.set(5_001)
        ticker.tick()

        fixture.clock.release()

        eventually { sender.closed }
        fixture.awaitState<SessionState.Advertising>()
        assertThat(sender.sent).containsExactly(ControlMessage.Pong(1))
    }
}
