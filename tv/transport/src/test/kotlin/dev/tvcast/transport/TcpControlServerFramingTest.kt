package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** docs/protocol.md §2.1: partial reads, several frames per read, and malformed frames. */
class TcpControlServerFramingTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    private val hello = ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a")

    @Test
    fun `a HELLO that arrives one byte at a time is understood`() {
        fixture.connect().use { sender ->
            sender.sendInFragments(ControlFrameCodec.encode(hello))

            assertThat((sender.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
        }
    }

    @Test
    fun `two frames in one write are both answered in order`() {
        fixture.connect().use { sender ->
            sender.sendRaw(ControlFrameCodec.encode(hello) + ControlFrameCodec.encode(ControlMessage.Ping(99)))

            assertThat((sender.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
            assertThat(sender.receive()).isEqualTo(ControlMessage.Pong(99))
        }
    }

    @Test
    fun `an oversize frame is a protocol error that ends the session with BYE protocol_error`() {
        fixture.connect().use { sender ->
            sender.send(hello)
            sender.receive()

            sender.sendRaw(byteArrayOf(0x00, 0x01, 0x00, 0x01)) // length 65537 > 65536

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `a payload missing required fields is a protocol error`() {
        fixture.connect().use { sender ->
            sender.sendRaw(frame(type = 0x01, json = """{"protocolVersion":1}"""))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
        }
    }

    @Test
    fun `a protocol error while streaming also releases the media receiver`() {
        fixture.connect().use { sender ->
            sender.send(hello)
            sender.receive()
            sender.send(
                ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null),
            )
            sender.receive()
            fixture.awaitState<SessionState.Streaming>()

            sender.sendRaw(frame(type = 0x30, json = "not json"))

            assertThat(sender.receiveUntilClosed()).containsExactly(ControlMessage.Bye("protocol_error"))
            fixture.awaitState<SessionState.Advertising>()
            assertThat(fixture.media.stops).isEqualTo(1)
        }
    }

    private fun frame(type: Int, json: String): ByteArray {
        val payload = json.encodeToByteArray()
        val length = payload.size + 1
        return byteArrayOf(
            (length ushr 24).toByte(),
            (length ushr 16).toByte(),
            (length ushr 8).toByte(),
            length.toByte(),
            type.toByte(),
        ) + payload
    }
}
