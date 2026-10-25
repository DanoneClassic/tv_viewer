package dev.tvcast.platform

import dev.tvcast.domain.VideoSize
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import dev.tvcast.protocol.H264CodecConfig
import dev.tvcast.protocol.RenderTimings
import dev.tvcast.protocol.RenderedPeriod
import dev.tvcast.transport.MonotonicClock
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.Test

/** One configured decoder instance behind the [DecoderCodec] port; MediaCodecVideoSink owns one at a time. */
class DecoderSessionTest {
    private val format = DecoderFormat(1920, 1080, H264CodecConfig(byteArrayOf(0, 0, 0, 1, 0x67), byteArrayOf(0, 0, 0, 1, 0x68)))
    private val keyframe = DecoderInput(byteArrayOf(1), 0, isKeyframe = true)
    private val pFrame = DecoderInput(byteArrayOf(2), 16_666, isKeyframe = false)

    @Test
    fun `the codec is configured for the format and started`() {
        val codec = FakeCodec()

        DecoderSession(codec, format)

        assertThat(codec.calls).containsExactly("configure 1920x1080", "start")
    }

    @Test
    fun `the configuring keyframe offered before the codec has a buffer is queued into its first buffer`() {
        val codec = FakeCodec()
        val session = DecoderSession(codec, format)

        assertThat(session.offer(keyframe, configuring = true)).isTrue()
        assertThat(codec.queued).isEmpty()

        codec.handBack(0)

        assertThat(codec.queued).containsExactly(0 to keyframe)
    }

    @Test
    fun `later frames go into buffers the codec handed back`() {
        val codec = FakeCodec()
        val session = DecoderSession(codec, format)
        codec.handBack(3)

        assertThat(session.offer(pFrame, configuring = false)).isTrue()
        assertThat(codec.queued).containsExactly(3 to pFrame)
    }

    @Test
    fun `a frame with no free buffer is accepted and queued when the codec hands one back`() {
        val codec = FakeCodec()
        val session = DecoderSession(codec, format)

        assertThat(session.offer(pFrame, configuring = false)).isTrue()
        assertThat(codec.queued).isEmpty()

        codec.handBack(4)

        assertThat(codec.queued).containsExactly(4 to pFrame)
    }

    @Test
    fun `a burst waiting for buffers is queued in order, each timed from its own arrival`() {
        val codec = FakeCodec()
        val timings = RenderTimings()
        var nowMs = 0L
        val session = DecoderSession(codec, format, timings, MonotonicClock { nowMs })
        val burst = (1..3).map { DecoderInput(byteArrayOf(it.toByte()), it * 16_666L, isKeyframe = false, arrivedAtMs = it * 10L) }
        burst.forEach { session.offer(it, configuring = false) }

        listOf(7, 2, 5).forEach { codec.handBack(it) }
        nowMs = 50
        burst.forEach { codec.output(it.presentationTimeUs) }

        assertThat(codec.queued).containsExactly(7 to burst[0], 2 to burst[1], 5 to burst[2])
        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 3, decodeMs = 30))
    }

    @Test
    fun `a frame the codec cannot take is declined`() {
        val codec = FakeCodec(fits = { false })
        val session = DecoderSession(codec, format)
        codec.handBack(0)

        assertThat(session.offer(pFrame, configuring = false)).isFalse()
    }

    @Test
    fun `a waiting keyframe that does not fit its buffer breaks the chain behind it`() {
        val codec = FakeCodec(fits = { !it.isKeyframe })
        val session = DecoderSession(codec, format)
        session.offer(keyframe, configuring = true)
        session.offer(pFrame, configuring = false)

        codec.handBack(0)
        codec.handBack(1)

        assertThat(codec.queued).isEmpty()
        assertThat(session.offer(pFrame, configuring = false)).isFalse()
        assertThat(codec.queued).isEmpty()
    }

    /** A keyframe with unchanged SPS/PPS is not a configuring frame, yet it repairs the chain on its own. */
    @Test
    fun `a keyframe offered right after a broken chain heals it`() {
        val nextPFrame = DecoderInput(byteArrayOf(3), 33_333, isKeyframe = false)
        val codec = FakeCodec(fits = { it != pFrame })
        val session = DecoderSession(codec, format)
        session.offer(pFrame, configuring = false)
        codec.handBack(0)

        assertThat(session.offer(keyframe, configuring = false)).isTrue()
        codec.handBack(1)
        assertThat(session.offer(nextPFrame, configuring = false)).isTrue()
        codec.handBack(2)

        assertThat(codec.queued).containsExactly(1 to keyframe, 2 to nextPFrame)
    }

    @Test
    fun `once the broken chain was reported, later frames go in again`() {
        val codec = FakeCodec(fits = { !it.isKeyframe })
        val session = DecoderSession(codec, format)
        session.offer(keyframe, configuring = true)
        codec.handBack(0)
        session.offer(pFrame, configuring = false)

        assertThat(session.offer(pFrame, configuring = false)).isTrue()
        codec.handBack(1)
        assertThat(codec.queued).containsExactly(1 to pFrame)
    }

    @Test
    fun `a waiting frame the codec throws on leaves the frames behind it unqueued`() {
        val codec = FakeCodec(throwsOn = { it.isKeyframe })
        val session = DecoderSession(codec, format)
        session.offer(keyframe, configuring = true)
        session.offer(pFrame, configuring = false)

        codec.handBack(0)
        codec.handBack(1)

        assertThat(session.failed).isTrue()
        assertThat(codec.queued).isEmpty()
    }

    @Test
    fun `a buffer handed back after close queues no stale frame`() {
        val codec = FakeCodec()
        val session = DecoderSession(codec, format)
        session.offer(keyframe, configuring = true)

        session.close()
        codec.handBack(0)

        assertThat(codec.calls).doesNotContain("queue")
    }

    @Test
    fun `a codec that cannot be configured is released, and the failure reported`() {
        val codec = FakeCodec(failOn = "configure")

        assertThatThrownBy { DecoderSession(codec, format) }.isInstanceOf(IllegalStateException::class.java)
        assertThat(codec.calls).endsWith("release")
    }

    @Test
    fun `a codec that cannot be started is released, and the failure reported`() {
        val codec = FakeCodec(failOn = "start")

        assertThatThrownBy { DecoderSession(codec, format) }.isInstanceOf(IllegalStateException::class.java)
        assertThat(codec.calls).endsWith("release")
    }

    @Test
    fun `a codec error marks the session failed`() {
        val codec = FakeCodec()
        val session = DecoderSession(codec, format)
        assertThat(session.failed).isFalse()

        codec.fail()

        assertThat(session.failed).isTrue()
    }

    @Test
    fun `a held frame the codec refuses on the callback thread marks the session failed`() {
        val codec = FakeCodec(failOn = "queue")
        val session = DecoderSession(codec, format)
        session.offer(keyframe, configuring = true)

        codec.handBack(0)

        assertThat(session.failed).isTrue()
    }

    @Test
    fun `a frame queued and then released for render is timed from its arrival`() {
        val codec = FakeCodec()
        val timings = RenderTimings()
        var nowMs = 0L
        val session = DecoderSession(codec, format, timings, MonotonicClock { nowMs })
        codec.handBack(3)
        session.offer(DecoderInput(byteArrayOf(2), 16_666, isKeyframe = false, arrivedAtMs = 100), configuring = false)

        nowMs = 112
        codec.output(16_666)

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 1, decodeMs = 12))
    }

    @Test
    fun `the held configuring frame is timed from its arrival too`() {
        val codec = FakeCodec()
        val timings = RenderTimings()
        var nowMs = 0L
        val session = DecoderSession(codec, format, timings, MonotonicClock { nowMs })
        session.offer(DecoderInput(byteArrayOf(1), 0, isKeyframe = true, arrivedAtMs = 50), configuring = true)
        codec.handBack(0)

        nowMs = 80
        codec.output(0)

        assertThat(timings.take()).isEqualTo(RenderedPeriod(frames = 1, decodeMs = 30))
    }

    @Test
    fun `a frame the codec has not released yet is not rendered`() {
        val codec = FakeCodec()
        val timings = RenderTimings()
        val session = DecoderSession(codec, format, timings, MonotonicClock { 5 })
        codec.handBack(0)
        session.offer(pFrame, configuring = false)

        assertThat(timings.take().frames).isZero()
    }

    /** T8.2: the screen fits what the decoder really shows, padding cropped off. */
    @Test
    fun `each output format the codec reports is passed on as the visible picture size`() {
        val codec = FakeCodec()
        val sizes = mutableListOf<VideoSize>()
        DecoderSession(codec, format, onVideoSize = { sizes += it })

        codec.outputFormat(DecodedFormat(1920, 1248, CropRect(0, 0, 1919, 1239)))
        codec.outputFormat(DecodedFormat(1280, 800, crop = null))

        assertThat(sizes).containsExactly(VideoSize(1920, 1240), VideoSize(1280, 800))
    }

    @Test
    fun `closing stops and releases the codec`() {
        val codec = FakeCodec()

        DecoderSession(codec, format).close()

        assertThat(codec.calls).endsWith("stop", "release")
    }

    @Test
    fun `closing a codec that cannot stop still releases it`() {
        val codec = FakeCodec(failOn = "stop")

        DecoderSession(codec, format).close()

        assertThat(codec.calls).endsWith("release")
    }

    private class FakeCodec(
        private val failOn: String? = null,
        private val fits: (DecoderInput) -> Boolean = { true },
        private val throwsOn: (DecoderInput) -> Boolean = { false },
    ) : DecoderCodec {
        val calls = mutableListOf<String>()
        val queued = mutableListOf<Pair<Int, DecoderInput>>()
        private var listener: DecoderCodec.Listener? = null

        fun handBack(index: Int) = checkNotNull(listener).onInputAvailable(index)

        fun fail() = checkNotNull(listener).onError()

        fun output(presentationTimeUs: Long) = checkNotNull(listener).onOutputReleased(presentationTimeUs)

        fun outputFormat(format: DecodedFormat) = checkNotNull(listener).onOutputFormat(format)

        private fun call(name: String) {
            calls += name
            if (name == failOn) throw IllegalStateException("$name failed")
        }

        override fun configure(format: DecoderFormat, listener: DecoderCodec.Listener) {
            this.listener = listener
            calls += "configure ${format.width}x${format.height}"
            if (failOn == "configure") throw IllegalStateException("configure failed")
        }

        override fun start() = call("start")

        override fun queue(index: Int, input: DecoderInput): Boolean {
            call("queue")
            if (throwsOn(input)) throw IllegalStateException("codec stopped")
            val fit = fits(input)
            if (fit) queued += index to input
            return fit
        }

        override fun stop() = call("stop")

        override fun release() = call("release")
    }
}
