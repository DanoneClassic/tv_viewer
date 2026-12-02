package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketException

/** STREAM_START opens the media port, STREAM_STOP and teardown close it (docs/protocol.md §2.3). */
class UdpMediaReceiverLifecycleTest {
    private val loopback = InetAddress.getLoopbackAddress()
    private val config = StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), audio = null)
    private val opened = mutableListOf<UdpMediaReceiver>()

    @AfterEach
    fun tearDown() = opened.forEach(UdpMediaReceiver::stop)

    private fun receiver(sink: RecordingVideoSink, port: Int = 0) =
        UdpMediaReceiver(video = sink, port = port, address = loopback).also { opened += it }

    private fun freePort(): Int = DatagramSocket(0, loopback).use { it.localPort }

    private fun canBind(port: Int): Boolean = try {
        DatagramSocket(InetSocketAddress(loopback, port)).close()
        true
    } catch (e: SocketException) {
        false
    }

    @Test
    fun `stop closes the port and stops the decoder`() {
        val sink = RecordingVideoSink()
        val media = receiver(sink)
        val port = media.start(config)

        media.stop()

        assertThat(canBind(port)).isTrue()
        assertThat(sink.stops).isEqualTo(1)
    }

    @Test
    fun `stop before any start does nothing`() {
        val sink = RecordingVideoSink()

        receiver(sink).stop()

        assertThat(sink.stops).isZero()
    }

    @Test
    fun `a configured port is the one opened and announced`() {
        val wanted = freePort()

        val port = receiver(RecordingVideoSink(), port = wanted).start(config)

        assertThat(port).isEqualTo(wanted)
        assertThat(canBind(wanted)).isFalse()
    }

    @Test
    fun `a port that cannot be opened fails the start without starting the decoder`() {
        DatagramSocket(0, loopback).use { taken ->
            val sink = RecordingVideoSink()
            val media = receiver(sink, port = taken.localPort)

            assertThatThrownBy { media.start(config) }.isInstanceOf(SocketException::class.java)
            assertThat(sink.started).isEmpty()
        }
    }

    @Test
    fun `a decoder that cannot start fails the start and leaves the port closed`() {
        val wanted = freePort()
        val media = receiver(RecordingVideoSink(failOnStart = true), port = wanted)

        assertThatThrownBy { media.start(config) }.isInstanceOf(IllegalStateException::class.java)
        assertThat(canBind(wanted)).isTrue()
    }

    @Test
    fun `a new stream after a stop starts from scratch, so its first keyframe is decoded whatever its frameId`() {
        val sink = RecordingVideoSink()
        val media = receiver(sink)
        MediaSender(media.start(config)).use { it.frame(50, keyframe = true) }
        eventually { sink.taken.size == 1 }
        media.stop()

        MediaSender(media.start(config)).use { it.frame(1, keyframe = true) }

        eventually { sink.taken.size == 2 }
        assertThat(sink.taken.map { it.frameId }).containsExactly(50L, 1L)
        assertThat(sink.started).hasSize(2)
    }

    @Test
    fun `a start while a stream is running replaces it and closes its port`() {
        val sink = RecordingVideoSink()
        val media = receiver(sink)
        val first = media.start(config)

        val second = media.start(config)

        assertThat(canBind(first)).isTrue()
        assertThat(sink.stops).isEqualTo(1)
        MediaSender(second).use { it.frame(1, keyframe = true) }
        eventually { sink.taken.isNotEmpty() }
    }

    @Test
    fun `a keyframe request callback that throws does not stop the receiver`() {
        val sink = RecordingVideoSink()
        val media = UdpMediaReceiver(
            video = sink,
            onKeyframeRequest = { throw IllegalStateException("control channel gone") },
            address = loopback,
        ).also { opened += it }

        MediaSender(media.start(config)).use { sender ->
            sender.frame(1)
            sender.frame(2, keyframe = true)

            eventually { sink.taken.isNotEmpty() }
        }
        assertThat(sink.offered).containsExactly(2L)
    }

    @Test
    fun `a decoder that throws loses that frame, not the receiver`() {
        val sink = RecordingVideoSink(throwing = setOf(2L))
        val requests = java.util.concurrent.atomic.AtomicInteger()
        val media = UdpMediaReceiver(video = sink, onKeyframeRequest = { requests.incrementAndGet() }, address = loopback).also { opened += it }

        MediaSender(media.start(config)).use { sender ->
            sender.frame(1, keyframe = true)
            sender.frame(2)
            sender.frame(3)
            sender.frame(4, keyframe = true)

            eventually { 4L in sink.offered }
        }
        assertThat(sink.offered).containsExactly(1L, 2L, 4L)
        assertThat(requests.get()).isEqualTo(1)
    }
}
