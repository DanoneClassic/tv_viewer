package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/**
 * docs/protocol.md §2.3 timeouts and keepalive, driven by the server's own ticks. The clock is
 * fake, so "5 s later" is one assignment; the (10 ms) ticks then carry that time into the session.
 */
class TcpControlServerTimeTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    private fun connected() = fixture.connect().also { sender ->
        sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        sender.receive()
        fixture.awaitState<SessionState.Connected>()
    }

    @Test
    fun `a sender that never says HELLO is dropped after 5 s`() {
        fixture.connect().use { sender ->
            fixture.awaitState<SessionState.Handshaking>()

            fixture.clock.set(5_001)

            assertThat(sender.receiveUntilClosed()).isEmpty()
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `the receiver sends a PING once a second while connected`() {
        connected().use { sender ->
            fixture.clock.set(1_000)

            assertThat(sender.receive()).isEqualTo(ControlMessage.Ping(1_000))
        }
    }

    @Test
    fun `a sender silent for more than 3 s is dropped`() {
        connected().use { sender ->
            fixture.clock.set(3_001)

            assertThat(sender.receiveUntilClosed()).isEmpty()
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `an unanswered PIN times out after 120 s with BYE timeout`() {
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-new", "MacBook", null))
            sender.receive()
            fixture.awaitState<SessionState.ShowingPin>()

            fixture.clock.set(120_001)

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("timeout"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }
}
