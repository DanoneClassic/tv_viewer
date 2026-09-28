package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ManualTicker
import dev.tvcast.transport.support.ScriptedChannel
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.jupiter.api.Test
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.concurrent.thread

/**
 * The input loop can be busy for a while (a slow adapter; here the fake clock holds it). Input
 * that piles up meanwhile must neither delay a due timeout nor be buffered without bound.
 */
class TcpControlServerBackpressureTest {

    private val ticker = ManualTicker()
    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"), ticker = ticker)

    @AfterEach
    fun stop() {
        fixture.clock.release()
        fixture.close()
    }

    /**
     * ~64 MB of 60 KB frames: far more than the socket buffers plus the bounded input queue hold.
     * While the loop is held, the receiver must stop reading, so the flooding thread is still
     * blocked in write() after [FLOOD_WINDOW_MS]. (An unbounded queue swallows it all in well under
     * a second.) The window is a lower bound for a negative check, not a wait for a result: a
     * correct receiver can never let the flood finish while its loop is held, however long we wait.
     */
    @Test
    fun `a peer flooding while the loop is busy is held back by TCP instead of being buffered`() {
        Socket().use { flooder ->
            flooder.connect(InetSocketAddress(InetAddress.getLoopbackAddress(), fixture.port))
            // Connected first: inside the handshake an unknown type would end the session (§2.2).
            flooder.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Hello(1, "mac-a", "MacBook", "token-a")))
            fixture.awaitState<SessionState.Connected>()
            fixture.clock.hold()
            flooder.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(1)))
            eventually { fixture.clock.holding }
            val frame = ControlFrameCodec.encode(BIG)
            val flood = thread(isDaemon = true) {
                try {
                    repeat(FLOOD_FRAMES) { flooder.getOutputStream().write(frame) }
                } catch (e: IOException) {
                    return@thread
                }
            }

            flood.join(FLOOD_WINDOW_MS)
            assertThat(flood.isAlive).describedAs("the whole flood was taken while the loop was held").isTrue()

            fixture.clock.release()
            flood.join(ServerFixture.SAFETY_MS)
            assertThat(flood.isAlive).describedAs("the flood still not taken after the loop resumed").isFalse()
            assertThat(fixture.server.state.value).isInstanceOf(SessionState.Connected::class.java)
        }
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

    private companion object {
        const val FLOOD_FRAMES = 1_100
        const val FLOOD_WINDOW_MS = 2_000L

        /** Unknown type: once connected it needs no reply, so only input handling is exercised. */
        val BIG = ControlMessage.Unknown(0x55, JsonObject(mapOf("pad" to JsonPrimitive("x".repeat(60_000)))))
    }
}
