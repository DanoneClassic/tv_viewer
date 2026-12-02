package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * What the video decoder adapter does with each frame the gate admits: it is configured from the
 * first config frame's SPS/PPS (csd-0/csd-1), reconfigured only when they change, and fed nothing
 * it cannot decode.
 */
class VideoDecoderPolicyTest {
    private val policy = VideoDecoderPolicy(width = 1920, height = 1080)

    private val config = H264CodecConfig(LONG + hex("6742c01f"), LONG + hex("68ce3c80"))
    private val otherConfig = H264CodecConfig(LONG + hex("6742c028"), LONG + hex("68ce3c80"))

    @Test
    fun `nothing is decoded before the first config frame`() {
        assertThat(policy.onFrame(frame(1))).isEqualTo(DecoderStep.Skip)
    }

    @Test
    fun `the first config frame configures the decoder with its SPS and PPS and is decoded`() {
        val keyframe = keyframe(1, config)

        val step = policy.onFrame(keyframe)

        assertThat(step).isEqualTo(
            DecoderStep.Configure(DecoderFormat(1920, 1080, config), DecoderInput(keyframe.data, 0, isKeyframe = true)),
        )
    }

    /** docs/protocol.md §3.2: said explicitly, so a decoder that ignores the VUI does not take limited range for full range. */
    @Test
    fun `the decoder is configured for BT_709 limited-range SDR video`() {
        val step = policy.onFrame(keyframe(1, config)) as DecoderStep.Configure

        assertThat(step.format.color).isEqualTo(VideoColor(ColorStandard.BT709, ColorRange.LIMITED, ColorTransfer.SDR_VIDEO))
    }

    @Test
    fun `frames after the config frame are queued`() {
        policy.onFrame(keyframe(1, config))
        val next = frame(2)

        assertThat(policy.onFrame(next)).isEqualTo(DecoderStep.Queue(DecoderInput(next.data, 16_666, isKeyframe = false)))
    }

    @Test
    fun `a later keyframe with the same parameter sets is queued without reconfiguring`() {
        policy.onFrame(keyframe(1, config))
        val again = keyframe(2, config)

        assertThat(policy.onFrame(again)).isEqualTo(DecoderStep.Queue(DecoderInput(again.data, 16_666, isKeyframe = true)))
    }

    @Test
    fun `new parameter sets reconfigure the decoder`() {
        policy.onFrame(keyframe(1, config))
        val resized = keyframe(2, otherConfig)

        assertThat(policy.onFrame(resized)).isEqualTo(
            DecoderStep.Configure(DecoderFormat(1920, 1080, otherConfig), DecoderInput(resized.data, 16_666, isKeyframe = true)),
        )
    }

    @Test
    fun `a config frame without parameter sets cannot start the decoder`() {
        val broken = ReassembledFrame(1, isKeyframe = true, isCodecConfig = true, timestamp = 0, data = LONG + hex("65888040"))

        assertThat(policy.onFrame(broken)).isEqualTo(DecoderStep.Skip)
    }

    @Test
    fun `a config frame without parameter sets is queued to a decoder that is already configured`() {
        policy.onFrame(keyframe(1, config))
        val broken = ReassembledFrame(2, isKeyframe = true, isCodecConfig = true, timestamp = 1500, data = LONG + hex("65888040"))

        assertThat(policy.onFrame(broken)).isEqualTo(DecoderStep.Queue(DecoderInput(broken.data, 16_666, isKeyframe = true)))
    }

    @Test
    fun `parameter sets in a frame not flagged as config are not looked at`() {
        val unflagged = ReassembledFrame(1, isKeyframe = true, isCodecConfig = false, timestamp = 0, data = config.sps + config.pps)

        assertThat(policy.onFrame(unflagged)).isEqualTo(DecoderStep.Skip)
    }

    @Test
    fun `after the decoder is released it waits for a config frame again, even with the same parameter sets`() {
        policy.onFrame(keyframe(1, config))
        policy.onDecoderReleased()

        assertThat(policy.onFrame(frame(2))).isEqualTo(DecoderStep.Skip)
        assertThat(policy.onFrame(keyframe(3, config))).isInstanceOf(DecoderStep.Configure::class.java)
    }

    @Test
    fun `presentation times count 90 kHz ticks from the first frame, across the u32 wrap`() {
        val first = 0xFFFF_FFFFL - 1499
        policy.onFrame(keyframe(1, config, timestamp = first))

        val afterWrap = policy.onFrame(frame(2, timestamp = 0)) as DecoderStep.Queue
        val oneSecondOn = policy.onFrame(frame(3, timestamp = 90_000 - 1500)) as DecoderStep.Queue

        assertThat(afterWrap.input.presentationTimeUs).isEqualTo(16_666)
        assertThat(oneSecondOn.input.presentationTimeUs).isEqualTo(1_000_000)
    }

    @Test
    fun `skipped frames still advance the presentation clock`() {
        policy.onFrame(frame(1, timestamp = 1000))
        val step = policy.onFrame(keyframe(2, config, timestamp = 1000 + 90_000)) as DecoderStep.Configure

        assertThat(step.input.presentationTimeUs).isEqualTo(1_000_000)
    }

    @ParameterizedTest(name = "{0}x{1} -> {2} bytes")
    @CsvSource(
        "1920, 1080, 3110400",  // one raw 4:2:0 frame: no access unit of this stream is bigger
        "1280, 720, 1382400",
        "3840, 2160, 8388608",  // capped at 8 MiB
        "16, 16, 65536",        // at least 64 KiB, headers included
    )
    fun `the decoder's input buffers hold one raw frame of the stream, within bounds`(width: Int, height: Int, bytes: Int) {
        assertThat(DecoderFormat(width, height, config).maxInputBytes).isEqualTo(bytes)
    }

    @Test
    fun `a decoder input remembers when its frame arrived, for the receive-to-render time`() {
        policy.onFrame(keyframe(1, config))
        val arrived = ReassembledFrame(2, isKeyframe = false, isCodecConfig = false, timestamp = 1500, data = LONG + hex("419a0c"), arrivedAtMs = 42)

        val step = policy.onFrame(arrived) as DecoderStep.Queue

        assertThat(step.input.arrivedAtMs).isEqualTo(42)
    }

    @Test
    fun `decoder inputs of different arrival times are different inputs`() {
        val input = DecoderInput(byteArrayOf(1), 5, isKeyframe = false, arrivedAtMs = 7)

        assertThat(input).isNotEqualTo(DecoderInput(byteArrayOf(1), 5, isKeyframe = false, arrivedAtMs = 8))
    }

    @Test
    fun `decoder inputs compare by their bytes`() {
        val input = DecoderInput(byteArrayOf(1, 2), 5, isKeyframe = false)

        assertThat(input).isEqualTo(DecoderInput(byteArrayOf(1, 2), 5, isKeyframe = false))
        assertThat(input.hashCode()).isEqualTo(DecoderInput(byteArrayOf(1, 2), 5, isKeyframe = false).hashCode())
        assertThat(input).isNotEqualTo(DecoderInput(byteArrayOf(1, 3), 5, isKeyframe = false))
        assertThat(input).isNotEqualTo(DecoderInput(byteArrayOf(1, 2), 6, isKeyframe = false))
        assertThat(input).isNotEqualTo(DecoderInput(byteArrayOf(1, 2), 5, isKeyframe = true))
    }

    private fun frame(frameId: Long, timestamp: Long = frameId * 1500 - 1500) =
        ReassembledFrame(frameId, isKeyframe = false, isCodecConfig = false, timestamp = timestamp, data = LONG + hex("419a0c") + frameId.toByte())

    private fun keyframe(frameId: Long, config: H264CodecConfig, timestamp: Long = frameId * 1500 - 1500) =
        ReassembledFrame(frameId, isKeyframe = true, isCodecConfig = true, timestamp = timestamp, data = config.sps + config.pps + LONG + hex("65888040"))

    private companion object {
        val LONG = byteArrayOf(0, 0, 0, 1)

        fun hex(text: String): ByteArray = text.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    }
}
