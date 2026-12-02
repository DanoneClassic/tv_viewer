package dev.tvcast.protocol

enum class ColorStandard { BT709 }

enum class ColorRange { LIMITED }

enum class ColorTransfer { SDR_VIDEO }

/** The colour description of a video stream: primaries/matrix, sample range and transfer curve. */
data class VideoColor(val standard: ColorStandard, val range: ColorRange, val transfer: ColorTransfer) {
    companion object {
        /** What the sender always encodes (docs/protocol.md §3.2). */
        val STREAM = VideoColor(ColorStandard.BT709, ColorRange.LIMITED, ColorTransfer.SDR_VIDEO)
    }
}

/**
 * What the H.264 decoder is configured with: the stream size, its csd-0/csd-1 and its [color]. The
 * colour is given explicitly because a decoder that ignores the SPS's VUI would otherwise guess, and
 * a guess of full range shows the stream's limited range washed out (docs/protocol.md §3.2).
 */
data class DecoderFormat(
    val width: Int,
    val height: Int,
    val config: H264CodecConfig,
    val color: VideoColor = VideoColor.STREAM,
) {
    /**
     * The decoder's input buffer size (MediaCodec's KEY_MAX_INPUT_SIZE): one raw 4:2:0 frame,
     * which no access unit of the stream outgrows, kept between 64 KiB and 8 MiB.
     */
    val maxInputBytes: Int
        get() = (width.toLong() * height * RAW_420_NUMERATOR / RAW_420_DENOMINATOR)
            .coerceIn(MIN_INPUT_BYTES, MAX_INPUT_BYTES)
            .toInt()

    private companion object {
        const val RAW_420_NUMERATOR = 3
        const val RAW_420_DENOMINATOR = 2
        const val MIN_INPUT_BYTES = 64L * 1024
        const val MAX_INPUT_BYTES = 8L * 1024 * 1024
    }
}

/** One access unit to queue into the decoder. */
class DecoderInput(
    val data: ByteArray,
    val presentationTimeUs: Long,
    val isKeyframe: Boolean,
    /** When the frame's last fragment arrived (monotonic ms): where its receive-to-render time starts. */
    val arrivedAtMs: Long = 0,
) {

    override fun equals(other: Any?): Boolean = other is DecoderInput &&
        data.contentEquals(other.data) &&
        presentationTimeUs == other.presentationTimeUs &&
        isKeyframe == other.isKeyframe &&
        arrivedAtMs == other.arrivedAtMs

    override fun hashCode(): Int =
        ((31 * data.contentHashCode() + presentationTimeUs.hashCode()) * 31 + isKeyframe.hashCode()) * 31 + arrivedAtMs.hashCode()

    override fun toString(): String = "DecoderInput(${data.size} bytes, pts=$presentationTimeUs us, keyframe=$isKeyframe)"
}

/** What the decoder adapter does with one frame. */
sealed interface DecoderStep {
    /** The decoder cannot take this frame (not configured yet): it is lost to the picture. */
    data object Skip : DecoderStep

    /** (Re)configure the decoder with [format], then queue [input]. */
    data class Configure(val format: DecoderFormat, val input: DecoderInput) : DecoderStep

    data class Queue(val input: DecoderInput) : DecoderStep
}

/**
 * The decisions behind the video decoder adapter: the decoder is configured from the SPS/PPS of
 * the first CODEC_CONFIG frame (docs/protocol.md §3.2), configured again only when they change
 * or after the decoder was released, and given nothing before that. Presentation times count the
 * 90 kHz `timestamp` (u32, wrapping) from the first frame seen; frames are rendered as soon as they
 * are decoded (docs/protocol.md §4 rule 7), so these only need to be increasing.
 *
 * Not thread-safe: owned by the single thread that feeds the decoder.
 */
class VideoDecoderPolicy(private val width: Int, private val height: Int) {
    private var configured: H264CodecConfig? = null
    private var lastTimestamp: Long? = null
    private var elapsedTicks = 0L

    fun onFrame(frame: ReassembledFrame): DecoderStep {
        val input = DecoderInput(frame.data, presentationTimeUs(frame.timestamp), frame.isKeyframe, frame.arrivedAtMs)
        val config = if (frame.isCodecConfig) H264CodecConfig.from(frame.data) else null
        if (config != null && config != configured) {
            configured = config
            return DecoderStep.Configure(DecoderFormat(width, height, config), input)
        }
        if (configured == null) return DecoderStep.Skip
        return DecoderStep.Queue(input)
    }

    /** The decoder was torn down (e.g. its surface went away): the next config frame sets it up again. */
    fun onDecoderReleased() {
        configured = null
    }

    private fun presentationTimeUs(timestamp: Long): Long {
        lastTimestamp?.let { elapsedTicks += u32Delta(from = it, to = timestamp) }
        lastTimestamp = timestamp
        return elapsedTicks * MICROS_PER_SECOND / VIDEO_CLOCK_HZ
    }

    private companion object {
        const val VIDEO_CLOCK_HZ = 90_000L
        const val MICROS_PER_SECOND = 1_000_000L
        const val U32_MASK = 0xFFFF_FFFFL
        const val HALF_U32 = 0x8000_0000L

        /** Signed distance on the u32 ring, so the step past 2^32 - 1 is +1, not -(2^32 - 1). */
        fun u32Delta(from: Long, to: Long): Long = ((to - from + HALF_U32) and U32_MASK) - HALF_U32
    }
}
