package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeError
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.FailingReadSocket
import dev.tvcast.transport.support.StalledSocket
import dev.tvcast.transport.support.eventually
import dev.tvcast.transport.support.loopbackPair
import dev.tvcast.transport.support.readUntilEof
import dev.tvcast.transport.support.readUntilEofOrReset
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.Socket
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** ControlConnection on a real loopback socket pair; timeouts are safety nets only. */
class ControlConnectionTest {

    private val sockets = mutableListOf<Socket>()

    private fun pair(): Pair<Socket, Socket> = loopbackPair().also { (a, b) ->
        sockets += a
        sockets += b
        b.soTimeout = SAFETY_MS.toInt()
    }

    @AfterEach
    fun closeSockets() = sockets.forEach { it.close() }

    /** Returns Unit on purpose: JUnit silently skips test methods that return a value. */
    private fun blocking(block: suspend kotlinx.coroutines.CoroutineScope.() -> Unit) {
        runBlocking { withTimeout(SAFETY_MS) { block() } }
    }

    @Test
    fun `turns on TCP_NODELAY so small control frames are not delayed`() {
        val (local, _) = pair()

        ControlConnection(local)

        assertThat(local.tcpNoDelay).isTrue()
    }

    @Test
    fun `decodes a frame that arrives in several small reads`() = blocking {
        val (local, peer) = pair()
        val hello = ControlMessage.Hello(1, "mac-1", "MacBook", null)
        peer.getOutputStream().write(ControlFrameCodec.encode(hello))

        val received = ControlConnection(local, Dispatchers.IO, readBufferSize = 3).incoming().take(1).toList()

        assertThat(received).containsExactly(ControlDecodeResult.Ok(hello))
    }

    @Test
    fun `decodes several frames from one read in order`() = blocking {
        val (local, peer) = pair()
        peer.getOutputStream().write(
            ControlFrameCodec.encode(ControlMessage.Ping(1)) + ControlFrameCodec.encode(ControlMessage.Ping(2)),
        )

        val received = ControlConnection(local).incoming().take(2).toList()

        assertThat(received).containsExactly(
            ControlDecodeResult.Ok(ControlMessage.Ping(1)),
            ControlDecodeResult.Ok(ControlMessage.Ping(2)),
        )
    }

    @Test
    fun `completes when the peer closes`() = blocking {
        val (local, peer) = pair()
        peer.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(7)))
        peer.close()

        val received = ControlConnection(local).incoming().toList()

        assertThat(received).containsExactly(ControlDecodeResult.Ok(ControlMessage.Ping(7)))
    }

    @Test
    fun `reports a malformed frame instead of failing`() = blocking {
        val (local, peer) = pair()
        peer.getOutputStream().write(byteArrayOf(0x00, 0x01, 0x00, 0x01)) // length 65537 > 65536

        val received = ControlConnection(local).incoming().take(1).toList()

        assertThat(received).containsExactly(ControlDecodeResult.Error(ControlDecodeError.OVERSIZE))
    }

    @Test
    fun `send writes exactly one encoded frame`() = blocking {
        val (local, peer) = pair()
        val connection = ControlConnection(local)

        connection.send(ControlMessage.Pong(42))
        connection.close()

        assertThat(peer.getInputStream().readUntilEof()).isEqualTo(ControlFrameCodec.encode(ControlMessage.Pong(42)))
    }

    @Test
    fun `close ends the peer's stream and completes our own reader`() = blocking {
        val (local, peer) = pair()
        val connection = ControlConnection(local)
        val reader = async { connection.incoming().toList() }

        connection.close()

        assertThat(reader.await()).isEmpty()
        assertThat(peer.getInputStream().read()).isEqualTo(-1)
    }

    /** send only queues the frame (it must never block the caller), so it reports refusal instead of throwing. */
    @Test
    fun `send after close is refused`() = blocking {
        val (local, _) = pair()
        val connection = ControlConnection(local)
        connection.close()

        assertThat(connection.send(ControlMessage.Ping(1))).isFalse()
    }

    @Test
    fun `a peer that never reads is hung up on once the outbound queue overflows`() {
        val (local, _) = pair()
        val connection = ControlConnection(local, outboundCapacity = 4)

        val accepted = generateSequence { connection.send(BIG) }.takeWhile { it }.take(MAX_SENDS).count()

        assertThat(accepted).isLessThan(MAX_SENDS)
        eventually { local.isClosed }
    }

    @Test
    fun `close gives up on a peer that never reads once the close timeout passes`() {
        val (local, peer) = pair()
        val connection = ControlConnection(local, outboundCapacity = STUCK_FRAMES, closeTimeout = 50.milliseconds)
        repeat(STUCK_FRAMES) { assertThat(connection.send(BIG)).isTrue() }

        connection.close()

        eventually { local.isClosed }
        assertThat(peer.getInputStream().readUntilEofOrReset().size)
            .isLessThan(STUCK_FRAMES * ControlFrameCodec.encode(BIG).size)
    }

    @Test
    fun `queues exactly outboundCapacity frames behind the one being written, then hangs up`() {
        val socket = StalledSocket()
        val connection = ControlConnection(socket, outboundCapacity = 4, closeTimeout = 1.minutes)
        assertThat(connection.send(ControlMessage.Ping(0))).isTrue()
        eventually { socket.writing }

        val queued = (1..4).map { connection.send(ControlMessage.Ping(it.toLong())) }

        assertThat(queued).containsOnly(true)
        assertThat(socket.isClosed).isFalse()
        assertThat(connection.send(ControlMessage.Ping(5))).isFalse()
        assertThat(socket.isClosed).isTrue()
    }

    @Test
    fun `send after close is refused while the queued frames still go out and the socket then closes`() {
        val socket = StalledSocket()
        val connection = ControlConnection(socket, closeTimeout = 1.minutes)
        connection.send(ControlMessage.Bye("user"))
        eventually { socket.writing }
        connection.close()

        assertThat(connection.send(ControlMessage.Ping(1))).isFalse()
        assertThat(socket.isClosed).describedAs("closing must not cut off the queued BYE").isFalse()

        socket.release()
        eventually { socket.isClosed }
        assertThat(socket.written).isEqualTo(ControlFrameCodec.encode(ControlMessage.Bye("user")))
    }

    @Test
    fun `abort closes at once even with frames still queued`() {
        val (local, _) = pair()
        val connection = ControlConnection(local, outboundCapacity = STUCK_FRAMES, closeTimeout = 1.minutes)
        repeat(STUCK_FRAMES) { connection.send(BIG) }

        connection.abort()

        assertThat(local.isClosed).isTrue()
    }

    @Test
    fun `close stops reading at once while queued frames are still being written`() = blocking {
        val (local, peer) = pair()
        val connection = ControlConnection(local, outboundCapacity = STUCK_FRAMES, closeTimeout = 1.minutes)
        val reader = async { connection.incoming().toList() }
        repeat(STUCK_FRAMES) { connection.send(BIG) }
        peer.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(1)))

        connection.close()

        reader.await()
        assertThat(local.isClosed).describedAs("still flushing to the peer").isFalse()
        connection.abort()
    }

    /**
     * The peer does not know we are closing and may keep sending (a heartbeat PING, say). On BSD
     * and macOS a socket shut down for input answers such data with a reset, which would drop the
     * frames we are still flushing, so closing must go on taking the peer's bytes until it is done.
     */
    @Test
    fun `close still flushes every queued frame while the peer keeps sending`() = blocking {
        val (local, peer) = pair()
        val connection = ControlConnection(local, outboundCapacity = STUCK_FRAMES, closeTimeout = 1.minutes)
        val reader = async { connection.incoming().toList() }
        repeat(STUCK_FRAMES) { connection.send(BIG) }
        connection.close()
        reader.await()

        peer.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(1)))

        assertThat(peer.getInputStream().readUntilEofOrReset().size)
            .isEqualTo(STUCK_FRAMES * ControlFrameCodec.encode(BIG).size)
    }

    /** A refused sender is never read; its HELLO left unread would turn our close into a reset. */
    @Test
    fun `close delivers the queued frames even when incoming was never collected and the peer had sent something`() {
        val (local, peer) = pair()
        peer.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(1)))
        val connection = ControlConnection(local, closeTimeout = 1.minutes)
        connection.send(ControlMessage.Bye("busy"))

        connection.close()

        assertThat(peer.getInputStream().readUntilEof()).isEqualTo(ControlFrameCodec.encode(ControlMessage.Bye("busy")))
    }

    /** Closing waits for the peer's end of stream; it must see it even when nobody collects incoming. */
    @Test
    fun `close of a never-collected connection lets go of the socket as soon as the peer closes`() {
        val (local, peer) = pair()
        val connection = ControlConnection(local, closeTimeout = 1.minutes)

        connection.close()
        peer.getInputStream().readUntilEof()
        peer.close()

        eventually { local.isClosed }
    }

    @Test
    fun `a collector that stops early closes the connection`() = blocking {
        val (local, peer) = pair()
        peer.getOutputStream().write(ControlFrameCodec.encode(ControlMessage.Ping(1)))

        ControlConnection(local).incoming().take(1).toList()

        assertThat(peer.getInputStream().read()).isEqualTo(-1)
    }

    /** On Android an exception that reaches a thread's uncaught handler kills the whole app. */
    @Test
    fun `a read that fails unexpectedly ends the stream instead of escaping as an uncaught exception`() {
        val uncaught = java.util.concurrent.CopyOnWriteArrayList<Throwable>()
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { _, e -> uncaught += e }
        try {
            val received = runBlocking { withTimeout(SAFETY_MS) { ControlConnection(FailingReadSocket()).incoming().toList() } }

            assertThat(received).isEmpty()
            Thread.sleep(UNCAUGHT_GRACE_MS)
            assertThat(uncaught).isEmpty()
        } finally {
            Thread.setDefaultUncaughtExceptionHandler(previous)
        }
    }

    private companion object {
        /** An uncaught exception is reported on the reader's thread just after the flow ends. */
        const val UNCAUGHT_GRACE_MS = 200L
        const val SAFETY_MS = 5_000L
        const val MAX_SENDS = 10_000

        /** 400 × 60 KB is far more than loopback socket buffers hold, so the writer gets stuck. */
        const val STUCK_FRAMES = 400

        val BIG = ControlMessage.Unknown(0x55, JsonObject(mapOf("pad" to JsonPrimitive("x".repeat(60_000)))))
    }
}
