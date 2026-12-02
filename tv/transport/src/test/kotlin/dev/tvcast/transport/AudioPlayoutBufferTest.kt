package dev.tvcast.transport

import dev.tvcast.transport.support.audioDatagram
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

/**
 * The jitter buffer's thread ownership (docs/protocol.md §4.6): the UDP receive thread offers
 * datagrams while the playback thread takes chunks, and the buffer behind them is reached only
 * through [AudioPlayoutBuffer]'s single lock.
 */
class AudioPlayoutBufferTest {

    @Test
    fun `an offered audio packet is the next chunk the player takes`() {
        val buffer = AudioPlayoutBuffer(startDepthMs = 5)

        buffer.offer(audioDatagram(sequence = 0, timestamp = 0, pcm = ByteArray(960) { 7 }))

        assertThat(buffer.nextChunk()).hasSize(960).containsOnly(7)
    }

    @Test
    fun `with nothing buffered the player takes 5 ms of silence`() {
        assertThat(AudioPlayoutBuffer().nextChunk()).hasSize(960).containsOnly(0)
    }

    @Test
    fun `a receive thread and a playback thread share it without tearing or reordering packets`() {
        val buffer = AudioPlayoutBuffer(startDepthMs = 5)
        val failure = AtomicReference<Throwable?>(null)
        val go = CountDownLatch(1)

        val receiver = thread(name = "test-receive", isDaemon = true) {
            go.await()
            for (index in 0 until PACKETS) {
                buffer.offer(audioDatagram(sequence = index, timestamp = index * 240L, pcm = numbered(index)))
            }
        }
        val player = thread(name = "test-playback", isDaemon = true) {
            go.await()
            try {
                var last = -1
                while (last < PACKETS - 1) {
                    val chunk = buffer.nextChunk()
                    if (chunk.all { it == 0.toByte() }) continue
                    val index = indexOf(chunk)
                    check(index > last) { "packet $index played after $last" }
                    last = index
                }
            } catch (e: Throwable) {
                failure.set(e)
            }
        }
        go.countDown()
        receiver.join(SAFETY_MS)
        player.join(SAFETY_MS)

        assertThat(receiver.isAlive || player.isAlive).describedAs("threads finished").isFalse()
        assertThat(failure.get()).isNull()
    }

    /** 960 bytes: the index (big-endian) and then a filler derived from it, never all zero. */
    private fun numbered(index: Int): ByteArray {
        val chunk = ByteBuffer.allocate(960).putInt(index)
        while (chunk.hasRemaining()) chunk.put(filler(index))
        return chunk.array()
    }

    /** The index of an intact numbered chunk; a torn one (two packets mixed) fails. */
    private fun indexOf(chunk: ByteArray): Int {
        check(chunk.size == 960) { "chunk of ${chunk.size} bytes" }
        val index = ByteBuffer.wrap(chunk).int
        check((4 until 960).all { chunk[it] == filler(index) }) { "torn chunk for packet $index" }
        return index
    }

    private fun filler(index: Int): Byte = (index % 251 + 1).toByte()

    private companion object {
        const val PACKETS = 20_000
        const val SAFETY_MS = 20_000L
    }
}
