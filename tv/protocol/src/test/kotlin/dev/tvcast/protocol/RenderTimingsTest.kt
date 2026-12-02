package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

/**
 * `decodeMs` (docs/protocol.md §4.8): from a frame's last fragment arriving to its output buffer
 * being released for render. The decoder adapter reports both ends from different threads.
 */
class RenderTimingsTest {
    private val timings = RenderTimings()

    @Test
    fun `nothing rendered means no frames and decodeMs 0`() {
        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 0, decodeMs = 0))
    }

    @Test
    fun `a rendered frame took from its arrival to its release`() {
        timings.onQueued(presentationTimeUs = 100, arrivedAtMs = 1_000)
        timings.onRendered(presentationTimeUs = 100, nowMs = 1_012)

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 1, decodeMs = 12))
    }

    @Test
    fun `decodeMs is the mean over the rendered frames, rounded half up`() {
        timings.onQueued(1, arrivedAtMs = 0)
        timings.onQueued(2, arrivedAtMs = 0)
        timings.onRendered(1, nowMs = 5)
        timings.onRendered(2, nowMs = 10)

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 2, decodeMs = 8))
    }

    @Test
    fun `taking starts the next period from zero`() {
        timings.onQueued(1, arrivedAtMs = 0)
        timings.onRendered(1, nowMs = 5)
        timings.take()

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 0, decodeMs = 0))
    }

    @Test
    fun `a release nobody queued is not a rendered frame`() {
        timings.onRendered(presentationTimeUs = 7, nowMs = 10)

        assertThat(timings.take().frames).isZero()
    }

    @Test
    fun `a frame is rendered once even if its release is reported twice`() {
        timings.onQueued(1, arrivedAtMs = 0)
        timings.onRendered(1, nowMs = 5)
        timings.onRendered(1, nowMs = 50)

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 1, decodeMs = 5))
    }

    @Test
    fun `frames the decoder never released are forgotten, oldest first, so memory stays bounded`() {
        val small = RenderTimings(capacity = 2)
        small.onQueued(1, arrivedAtMs = 0)
        small.onQueued(2, arrivedAtMs = 0)
        small.onQueued(3, arrivedAtMs = 0)

        small.onRendered(1, nowMs = 5)
        small.onRendered(3, nowMs = 5)

        assertThat(small.take().frames).isEqualTo(1)
    }

    @Test
    fun `the codec thread and the receive thread can report at the same time`() {
        val start = CountDownLatch(1)
        val producer = thread { start.await(); repeat(COUNT) { timings.onQueued(it.toLong(), arrivedAtMs = 0) } }
        val consumer = thread { start.await(); repeat(COUNT) { timings.onRendered(it.toLong(), nowMs = 1) } }
        start.countDown()
        producer.join()
        consumer.join()
        // Whatever interleaving happened, a late release of the remaining ones is still consistent.
        repeat(COUNT) { timings.onRendered(it.toLong(), nowMs = 1) }

        assertThat(timings.take().frames).isLessThanOrEqualTo(COUNT.toLong())
    }

    private companion object {
        const val COUNT = 1_000
    }
}
