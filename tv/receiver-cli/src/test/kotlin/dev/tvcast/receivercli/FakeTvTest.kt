package dev.tvcast.receivercli

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlFrameDecoder
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.JcaHmacSha256
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetAddress
import java.net.Socket

/** The fake TV is driven like the Mac would: HELLO, PIN, token, PING, BYE over loopback. */
class FakeTvTest {

    private val tv = FakeTv.start(CliOptions(pin = "4821", deviceId = "tv-test", deviceName = "Test TV"))

    @AfterEach
    fun stop() = tv.close()

    private class Sender(port: Int) : AutoCloseable {
        private val socket = Socket(InetAddress.getLoopbackAddress(), port).apply { soTimeout = 5_000 }
        private val decoder = ControlFrameDecoder()
        private val pending = ArrayDeque<ControlDecodeResult>()

        fun send(message: ControlMessage) = socket.getOutputStream().run {
            write(ControlFrameCodec.encode(message))
            flush()
        }

        fun receive(): ControlMessage? {
            while (pending.isEmpty()) {
                val chunk = ByteArray(1024)
                val read = socket.getInputStream().read(chunk)
                if (read < 0) return null
                pending += decoder.feed(chunk.copyOf(read))
            }
            return (pending.removeFirst() as ControlDecodeResult.Ok).message
        }

        override fun close() = socket.close()
    }

    private fun Sender.pair(): String {
        send(ControlMessage.Hello(1, "mac-1", "MacBook", null))
        val ack = receive() as ControlMessage.HelloAck
        val proof = PairingVerifier(JcaHmacSha256()).proofFor("4821", Nonce(ack.nonce!!), "mac-1")
        send(ControlMessage.PairConfirm(proof))
        return (receive() as ControlMessage.PairResult).pairingToken!!
    }

    @Test
    fun `it announces itself and asks an unknown sender to pair`() {
        Sender(tv.port).use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-1", "MacBook", null))

            val ack = sender.receive() as ControlMessage.HelloAck
            assertThat(ack.status).isEqualTo("pairing_required")
            assertThat(ack.deviceId).isEqualTo("tv-test")
            assertThat(ack.deviceName).isEqualTo("Test TV")
        }
    }

    @Test
    fun `the fixed pin pairs the sender`() {
        Sender(tv.port).use { sender ->
            assertThat(sender.pair()).isNotBlank()
        }
    }

    @Test
    fun `a paired sender reconnects with its token and no pin`() {
        val token = Sender(tv.port).use { first ->
            first.pair().also {
                first.send(ControlMessage.Bye("user"))
                while (first.receive() != null) Unit
            }
        }

        Sender(tv.port).use { second ->
            second.send(ControlMessage.Hello(1, "mac-1", "MacBook", token))

            assertThat((second.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
        }
    }

    @Test
    fun `it answers a ping with a pong carrying the same timestamp`() {
        Sender(tv.port).use { sender ->
            sender.pair()
            sender.send(ControlMessage.Ping(777))

            assertThat(sender.receive()).isEqualTo(ControlMessage.Pong(777))
        }
    }

    @Test
    fun `a bye from the sender closes the connection`() {
        Sender(tv.port).use { sender ->
            sender.pair()
            sender.send(ControlMessage.Bye("user"))

            assertThat(sender.receive()).isNull()
        }
    }
}
