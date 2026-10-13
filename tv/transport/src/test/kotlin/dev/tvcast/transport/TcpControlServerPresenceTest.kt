package dev.tvcast.transport

import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.RepeatedTest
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

    /**
     * A presence change queued for the input loop just before the service stops must not be lost:
     * the next start serves with it. The loop is held inside a tick (the clock blocks) while the
     * change is queued and close() has asked the loop to stop, so both wait for it at once.
     */
    @RepeatedTest(5)
    fun `the app shown just before the server closes is shown when it serves again`() {
        val tv = server(ReceiverPresence.NOT_SHOWN)
        changePresenceWhileClosing(tv, ReceiverPresence.SHOWN)
        tv.restart()

        tv.connect().use { sender ->
            sender.send(hello(intent = "reconnect"))

            assertThat(sender.receive()).isInstanceOf(ControlMessage.HelloAck::class.java)
        }
    }

    @RepeatedTest(5)
    fun `the app hidden just before the server closes is hidden when it serves again`() {
        val tv = server(ReceiverPresence.SHOWN)
        changePresenceWhileClosing(tv, ReceiverPresence.NOT_SHOWN)
        tv.restart()

        tv.connect().use { sender ->
            sender.send(hello(intent = "reconnect"))

            assertThat(sender.receive()).isEqualTo(ControlMessage.Bye("user"))
        }
        assertThat(tv.media.started).isEmpty()
    }

    /** Queues [presence] and asks the server to close while its loop is busy, then lets the loop go on; returns once closed. */
    private fun changePresenceWhileClosing(tv: ServerFixture, presence: ReceiverPresence) {
        tv.clock.hold()
        eventually { tv.clock.holding }
        tv.server.setPresence(presence)
        val closer = Thread { tv.close() }.apply { start() }
        // close() has queued its stop and now waits for the loop.
        eventually { closer.state == Thread.State.WAITING || closer.state == Thread.State.TIMED_WAITING }
        tv.clock.release()
        closer.join()
    }

    private fun hello(intent: String) = ControlMessage.Hello(1, MAC, "MacBook A", TOKEN, intent)

    private companion object {
        const val MAC = "mac-a"
        const val TOKEN = "token-a"
    }
}
