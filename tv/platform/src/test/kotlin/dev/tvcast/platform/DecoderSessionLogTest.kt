package dev.tvcast.platform

import dev.tvcast.domain.SessionLog
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import dev.tvcast.protocol.H264CodecConfig
import dev.tvcast.transport.MonotonicClock
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.Test

/** What the decoder tells `adb logcat -s TvCast` about its life: configure, release, errors and frames it turned away. */
class DecoderSessionLogTest {
    private val format = DecoderFormat(1920, 1080, H264CodecConfig(ByteArray(5), ByteArray(3)))
    private val pFrame = DecoderInput(byteArrayOf(2), 16_666, isKeyframe = false)
    private val log = RecordedLog()
    private var nowMs = 0L
    private val clock = MonotonicClock { nowMs }

    @Test
    fun `configuring says which decoder, the size and the codec config sizes`() {
        DecoderSession(LoggedCodec(), format, clock = clock, log = log)

        assertThat(log.lines).containsExactly("decoder: configured OMX.fake.avc 1920x1080 sps=5B pps=3B")
    }

    @Test
    fun `a codec that cannot be configured logs the failure as a warning`() {
        assertThatThrownBy { DecoderSession(LoggedCodec(failConfigure = true), format, clock = clock, log = log) }
            .isInstanceOf(IllegalStateException::class.java)

        assertThat(log.warnings).containsExactly("decoder: configure failed OMX.fake.avc: no such profile")
    }

    @Test
    fun `closing logs the release`() {
        val session = DecoderSession(LoggedCodec(), format, clock = clock, log = log)

        session.close()

        assertThat(log.lines).contains("decoder: released OMX.fake.avc")
    }

    @Test
    fun `closing twice does not throw`() {
        val session = DecoderSession(LoggedCodec(), format, clock = clock, log = log)
        session.close()

        session.close()

        assertThat(log.lines).containsOnlyOnce("decoder: released OMX.fake.avc")
    }

    @Test
    fun `a codec error is a warning`() {
        val codec = LoggedCodec()
        DecoderSession(codec, format, clock = clock, log = log)

        codec.listener.onError()

        assertThat(log.warnings).containsExactly("decoder: error OMX.fake.avc")
    }

    @Test
    fun `a held frame the codec refuses is a warning`() {
        val codec = LoggedCodec(failQueue = true)
        val session = DecoderSession(codec, format, clock = clock, log = log)
        session.offer(DecoderInput(byteArrayOf(1), 0, isKeyframe = true), configuring = true)

        codec.listener.onInputAvailable(0)

        assertThat(log.warnings).containsExactly("decoder: queue failed OMX.fake.avc")
    }

    @Test
    fun `a frame waiting for an input buffer is no warning`() {
        val session = DecoderSession(LoggedCodec(), format, clock = clock, log = log)

        session.offer(pFrame, configuring = false)

        assertThat(log.warnings).isEmpty()
    }

    @Test
    fun `a frame overflowing the waiting frames is a declined warning`() {
        val session = DecoderSession(LoggedCodec(), format, clock = clock, log = log)

        repeat(8) { session.offer(pFrame, configuring = false) }
        assertThat(log.warnings).isEmpty()

        assertThat(session.offer(pFrame, configuring = false)).isFalse()
        assertThat(log.warnings).containsExactly("decoder: declined frame")
    }

    @Test
    fun `a waiting frame that does not fit its buffer is a declined warning`() {
        val codec = LoggedCodec(fits = false)
        val session = DecoderSession(codec, format, clock = clock, log = log)
        session.offer(pFrame, configuring = false)

        codec.listener.onInputAvailable(0)

        assertThat(log.warnings).containsExactly("decoder: declined frame")
    }

    @Test
    fun `frames declined within 250 ms are one warning with the rest counted`() {
        val codec = LoggedCodec(fits = false)
        val session = DecoderSession(codec, format, clock = clock, log = log)
        (0..2).forEach { codec.listener.onInputAvailable(it) }

        session.offer(pFrame, configuring = false)
        nowMs = 100
        session.offer(pFrame, configuring = false)
        nowMs = 250
        session.offer(pFrame, configuring = false)

        assertThat(log.warnings).containsExactly(
            "decoder: declined frame",
            "decoder: declined frame (+1 suppressed)",
        )
    }

    private class RecordedLog : SessionLog {
        val lines = mutableListOf<String>()
        val warnings = mutableListOf<String>()

        override fun record(line: String) {
            lines += line
        }

        override fun warn(line: String) {
            warnings += line
            record(line)
        }
    }

    /** Behaves like MediaCodec where it matters here: a released codec no longer answers [name]. */
    private class LoggedCodec(
        private val failConfigure: Boolean = false,
        private val failQueue: Boolean = false,
        private val fits: Boolean = true,
    ) : DecoderCodec {
        private var released = false
        override val name: String
            get() = if (released) throw IllegalStateException("codec is released already") else "OMX.fake.avc"
        lateinit var listener: DecoderCodec.Listener

        override fun configure(format: DecoderFormat, listener: DecoderCodec.Listener) {
            this.listener = listener
            if (failConfigure) throw IllegalStateException("no such profile")
        }

        override fun start() = Unit

        override fun queue(index: Int, input: DecoderInput): Boolean {
            if (failQueue) throw IllegalStateException("codec stopped")
            return fits
        }

        override fun stop() = Unit

        override fun release() {
            released = true
        }
    }
}
