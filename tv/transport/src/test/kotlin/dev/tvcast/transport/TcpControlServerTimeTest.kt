package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.readUntilEofOrReset
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.concurrent.thread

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

    /**
     * 4 M PINGs, sent in batches, from a peer with a tiny receive window that never reads a PONG.
     * The receiver must neither stall on its replies nor buffer the flood: the flood ends (the
     * receiver hangs up on it or has taken it all), the handshake timeout still fires, and the
     * peer's connection is closed.
     */
    @Test
    fun `a sender that floods PINGs without reading is still dropped by the handshake timeout`() {
        Socket().use { flooder ->
            flooder.receiveBufferSize = 4 * 1024
            flooder.soTimeout = ServerFixture.SAFETY_MS.toInt()
            flooder.connect(InetSocketAddress(InetAddress.getLoopbackAddress(), fixture.port))
            fixture.awaitState<SessionState.Handshaking>()
            val ping = ControlFrameCodec.encode(ControlMessage.Ping(1))
            val batch = ByteArray(ping.size * PINGS_PER_BATCH) { ping[it % ping.size] }
            val flood = thread(isDaemon = true) {
                try {
                    repeat(BATCHES) { flooder.getOutputStream().write(batch) }
                } catch (e: IOException) {
                    return@thread // the receiver hung up on the flood
                }
            }
            flood.join(FLOOD_SAFETY_MS)
            assertThat(flood.isAlive).describedAs("flood still being written").isFalse()

            fixture.clock.set(5_001)

            fixture.awaitState<SessionState.Advertising>()
            flooder.getInputStream().readUntilEofOrReset()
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

    private companion object {
        const val PINGS_PER_BATCH = 1_000
        const val BATCHES = 4_000
        const val FLOOD_SAFETY_MS = 10_000L
    }
}
