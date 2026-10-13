package dev.tvcast.transport

import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatCode
import dev.tvcast.transport.support.TestSender
import org.junit.jupiter.api.RepeatedTest
import org.junit.jupiter.api.Test
import java.net.ConnectException
import java.net.InetAddress
import java.net.SocketException
import java.util.concurrent.atomic.AtomicInteger

class TcpControlServerLifecycleTest {

    /** docs/architecture.md "Resilience (T7.3)": the sender hears why at once instead of waiting out the heartbeat. */
    @Test
    fun `closing the server says BYE user to the active sender and disconnects it`() {
        val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            fixture.awaitState<SessionState.Connected>()

            fixture.close()

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
    }

    @Test
    fun `closing the server while streaming stops the media receiver and returns to advertising`() {
        val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            fixture.close()

            assertThat(fixture.media.stops).isEqualTo(1)
            assertThat(fixture.server.state.value).isEqualTo(SessionState.Advertising)
            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
    }

    /**
     * Closing a listener while another thread is blocked in accept() is not atomic on every
     * kernel: a connect in that window can still be accepted. Such a late sender must be hung up
     * on, never left waiting, so the test accepts either outcome but not an open, silent socket.
     */
    @RepeatedTest(20)
    fun `a sender connecting after close is refused or hung up on`() {
        val fixture = ServerFixture()
        fixture.close()

        val late = try {
            TestSender(fixture.port)
        } catch (e: ConnectException) {
            return
        }
        late.use {
            try {
                it.send(ControlMessage.Hello(1, "mac-a", "MacBook A", null))
            } catch (e: SocketException) {
                return // already reset by the receiver
            }
            assertThat(it.receiveUntilClosedOrReset()).isEmpty()
        }
    }

    /** The app restarts the server on its fixed control port; close() must have let go of it. */
    @RepeatedTest(20)
    fun `the control port can be bound again as soon as close returns`() {
        val first = ServerFixture()
        first.close()

        val second = unstartedServer()
        try {
            assertThat(second.start(port = first.port, address = InetAddress.getLoopbackAddress()))
                .isEqualTo(first.port)
        } finally {
            second.close()
        }
    }

    @Test
    fun `closing the server hangs up on the active sender before it returns`() {
        val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
        val sender = ScriptedChannel()
        fixture.server.attach(sender)
        sender.deliver(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        fixture.awaitState<SessionState.Connected>()

        fixture.close()

        assertThat(sender.closed).isTrue()
        assertThat(sender.sent.last()).isEqualTo(ControlMessage.Bye("user"))
        assertThat(fixture.server.state.value).isEqualTo(SessionState.Advertising)
    }

    @Test
    fun `a sender handed over after close is refused and hung up on`() {
        val fixture = ServerFixture()
        fixture.close()
        val late = ScriptedChannel()

        assertThat(fixture.server.attach(late)).isFalse()
        assertThat(late.closed).isTrue()
    }

    @Test
    fun `a sender still waiting in the queue when the server closes is hung up on`() {
        val server = unstartedServer()
        val waiting = ScriptedChannel()
        assertThat(server.attach(waiting)).isTrue()

        server.close()

        assertThat(waiting.closed).isTrue()
    }

    @Test
    fun `a connection that fails to set up is hung up on and the next sender is still served`() {
        val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
        val failures = AtomicInteger(1)
        fixture.server.connectionFactory = { socket ->
            if (failures.getAndDecrement() > 0) throw SocketException("reset before setup")
            ControlConnection(socket)
        }
        try {
            TestSender(fixture.port).use { broken ->
                assertThat(broken.receiveUntilClosedOrReset()).isEmpty()
            }
            fixture.connect().use { next ->
                next.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
                assertThat((next.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
            }
        } finally {
            fixture.close()
        }
    }

    @Test
    fun `closing a server that never started is harmless`() {
        val server = unstartedServer()

        assertThatCode { server.close() }.doesNotThrowAnyException()
    }

    @Test
    fun `closing twice is harmless`() {
        val fixture = ServerFixture()
        fixture.close()

        assertThatCode { fixture.close() }.doesNotThrowAnyException()
    }

    private fun unstartedServer(): TcpControlServer {
        val trust = InMemoryTrustStore()
        val random = SecureRandomSource()
        return TcpControlServer(
            session = ReceiverSession(
                ServerFixture.IDENTITY,
                trust,
                PinGenerator(random),
                NonceGenerator(random),
                TokenGenerator(random),
                PairingVerifier(JcaHmacSha256()),
            ),
            trustStore = trust,
            media = RecordingMediaPipeline(),
        )
    }
}
