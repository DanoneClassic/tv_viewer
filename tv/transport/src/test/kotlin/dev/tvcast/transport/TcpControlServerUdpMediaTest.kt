package dev.tvcast.transport

import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketException

/** docs/protocol.md §2.3 with the real UDP receiver: the port in STREAM_STARTED is open exactly while streaming. */
class TcpControlServerUdpMediaTest {
    private val loopback = InetAddress.getLoopbackAddress()
    private val decoder = RecordingVideoSink()
    private val fixture = ServerFixture(
        trustStore = InMemoryTrustStore("mac-a" to "token-a"),
        pipeline = UdpMediaReceiver(video = decoder, address = loopback),
    )

    @AfterEach
    fun stop() = fixture.close()

    private fun TestSender.streamOnPort(): Int {
        send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
        receive()
        send(ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000), audio = null))
        val started = receive() as ControlMessage.StreamStarted
        fixture.awaitState<SessionState.Streaming>()
        return started.mediaPort
    }

    private fun isOpen(port: Int): Boolean = try {
        DatagramSocket(InetSocketAddress(loopback, port)).close()
        false
    } catch (e: SocketException) {
        true
    }

    @Test
    fun `STREAM_STARTED announces the UDP port that feeds the decoder`() {
        fixture.connect().use { sender ->
            val port = sender.streamOnPort()

            MediaSender(port).use { it.frame(1, keyframe = true) }

            eventually { decoder.taken.isNotEmpty() }
        }
    }

    @Test
    fun `STREAM_STOP closes the media port`() {
        fixture.connect().use { sender ->
            val port = sender.streamOnPort()

            sender.send(ControlMessage.StreamStop())

            fixture.awaitState<SessionState.Connected>()
            assertThat(isOpen(port)).isFalse()
            assertThat(decoder.stops).isEqualTo(1)
        }
    }

    @Test
    fun `the sender hanging up closes the media port`() {
        fixture.connect().use { sender ->
            val port = sender.streamOnPort()

            sender.hangUp()

            fixture.awaitState<SessionState.Advertising>()
            assertThat(isOpen(port)).isFalse()
        }
    }

    @Test
    fun `stopping the receiver closes the media port`() {
        fixture.connect().use { sender ->
            val port = sender.streamOnPort()

            fixture.close()

            assertThat(isOpen(port)).isFalse()
        }
    }
}
