package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeError
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.loopbackPair
import dev.tvcast.transport.support.readUntilEof
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.io.IOException
import java.net.Socket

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

    @Test
    fun `send after close fails with an IOException`() = blocking {
        val (local, _) = pair()
        val connection = ControlConnection(local)
        connection.close()

        assertThatThrownBy { runBlocking { connection.send(ControlMessage.Ping(1)) } }
            .isInstanceOf(IOException::class.java)
    }

    private companion object {
        const val SAFETY_MS = 5_000L
    }
}
