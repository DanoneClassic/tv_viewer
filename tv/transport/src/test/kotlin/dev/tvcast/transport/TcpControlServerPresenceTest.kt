package dev.tvcast.transport

import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.util.concurrent.atomic.AtomicInteger

/**
 * ADR-007 through real sockets: the server keeps serving while the TV app is not shown, brings the
 * app forward for a sender the user chose and answers it once the app is shown, and turns an
 * automatic retry away with BYE user.
 */
class TcpControlServerPresenceTest {

    private val launches = AtomicInteger()
    private var fixture: ServerFixture? = null

    @AfterEach
    fun tearDown() {
        fixture?.close()
    }

    private fun server(presence: ReceiverPresence, launcher: ForegroundLauncher = countingLauncher(allowed = true)) =
        ServerFixture(
            trustStore = InMemoryTrustStore(MAC to TOKEN),
            presence = presence,
            foreground = launcher,
        ).also { fixture = it }

    private fun countingLauncher(allowed: Boolean) = ForegroundLauncher {
        launches.incrementAndGet()
        allowed
    }

    @Test
    fun `an automatic retry while the app is not shown hears BYE user and starts nothing`() {
        val tv = server(ReceiverPresence.NOT_SHOWN)
        tv.connect().use { sender ->
            sender.send(hello(intent = "reconnect"))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
        assertThat(launches.get()).isZero()
        assertThat(tv.media.started).isEmpty()
    }

    @Test
    fun `a connect the user chose brings the app forward and is answered once the app is shown`() {
        val tv = server(ReceiverPresence.NOT_SHOWN)
        tv.connect().use { sender ->
            sender.send(hello(intent = "user"))
            tv.awaitState<SessionState.AwaitingForeground>()
            assertThat(launches.get()).isEqualTo(1)

            tv.server.setPresence(ReceiverPresence.SHOWN)

            assertThat((sender.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
            tv.awaitState<SessionState.Connected>()
        }
    }

    @Test
    fun `an app that may not come forward means BYE user`() {
        val tv = server(ReceiverPresence.NOT_SHOWN, countingLauncher(allowed = false))
        tv.connect().use { sender ->
            sender.send(hello(intent = "user"))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
        assertThat(launches.get()).isEqualTo(1)
    }

    @Test
    fun `a launcher that throws means BYE user, and the next sender is still served`() {
        val tv = server(ReceiverPresence.NOT_SHOWN, ForegroundLauncher { throw SecurityException("background start blocked") })
        tv.connect().use { sender ->
            sender.send(hello(intent = "user"))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
        tv.connect().use { next ->
            next.send(hello(intent = "reconnect"))

            assertThat(next.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
    }

    @Test
    fun `hiding the app while streaming says BYE user, stops the media and keeps serving`() {
        val tv = server(ReceiverPresence.SHOWN)
        tv.connect().use { sender ->
            sender.send(hello(intent = "user"))
            sender.receive()
            sender.send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null))
            sender.receive()
            tv.awaitState<SessionState.Streaming>()

            tv.server.setPresence(ReceiverPresence.NOT_SHOWN)

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
        assertThat(tv.media.stops).isEqualTo(1)
        tv.connect().use { next ->
            next.send(hello(intent = "user"))
            tv.awaitState<SessionState.AwaitingForeground>()
        }
    }

    @Test
    fun `the presence told while the server is closed holds once it serves again`() {
        val tv = server(ReceiverPresence.SHOWN)
        tv.close()

        tv.server.setPresence(ReceiverPresence.NOT_SHOWN)
        tv.restart()

        tv.connect().use { sender ->
            sender.send(hello(intent = "reconnect"))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("user"))
        }
    }

    private fun hello(intent: String) = ControlMessage.Hello(1, MAC, "MacBook A", TOKEN, intent)

    private companion object {
        const val MAC = "mac-a"
        const val TOKEN = "token-a"
    }
}
