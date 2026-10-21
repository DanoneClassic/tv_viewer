package dev.tvcast.platform

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.view.Surface
import dev.tvcast.protocol.ColorRange
import dev.tvcast.protocol.ColorStandard
import dev.tvcast.protocol.ColorTransfer
import dev.tvcast.protocol.DecoderFormat
import dev.tvcast.protocol.DecoderInput
import java.nio.ByteBuffer

/**
 * Thin asynchronous H.264 `MediaCodec` for [DecoderCodec], rendering to [surface]. Output is
 * rendered the moment it is decoded, not at its presentation time (docs/protocol.md §4 rule 7).
 * Callbacks run on [handler]'s thread.
 */
class AndroidDecoderCodec(private val surface: Surface, private val handler: Handler) : DecoderCodec {
    private val codec = MediaCodec.createDecoderByType(MIME)

    override val name: String get() = codec.name

    override fun configure(format: DecoderFormat, listener: DecoderCodec.Listener) {
        codec.setCallback(Callbacks(listener), handler)
        codec.configure(mediaFormat(format), surface, null, 0)
    }

    override fun start() = codec.start()

    override fun queue(index: Int, input: DecoderInput): Boolean {
        val buffer = codec.getInputBuffer(index)
        if (buffer == null || buffer.capacity() < input.data.size) {
            // Hand the buffer back empty, or the codec would never offer it again.
            codec.queueInputBuffer(index, 0, 0, input.presentationTimeUs, 0)
            return false
        }
        buffer.clear()
        buffer.put(input.data)
        val flags = if (input.isKeyframe) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
        codec.queueInputBuffer(index, 0, input.data.size, input.presentationTimeUs, flags)
        return true
    }

    override fun stop() = codec.stop()

    override fun release() = codec.release()

    private class Callbacks(private val listener: DecoderCodec.Listener) : MediaCodec.Callback() {
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) = listener.onInputAvailable(index)

        override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
            try {
                codec.releaseOutputBuffer(index, true)
                listener.onOutputReleased(info.presentationTimeUs)
            } catch (e: IllegalStateException) {
                // The codec was stopped while this callback was in flight.
            }
        }

        override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) = listener.onError()

        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) = listener.onOutputFormat(decodedFormat(format))
    }

    private companion object {
        const val MIME = MediaFormat.MIMETYPE_VIDEO_AVC
        val CROP_KEYS = listOf("crop-left", "crop-top", "crop-right", "crop-bottom")

        /** The crop keys are only public from API 33 but reported by decoders long before; all four or none. */
        fun decodedFormat(format: MediaFormat): DecodedFormat {
            val crop = if (CROP_KEYS.all(format::containsKey)) CROP_KEYS.map(format::getInteger) else null
            return DecodedFormat(
                format.getInteger(MediaFormat.KEY_WIDTH),
                format.getInteger(MediaFormat.KEY_HEIGHT),
                crop?.let { (left, top, right, bottom) -> CropRect(left, top, right, bottom) },
            )
        }
        const val REALTIME_PRIORITY = 0

        fun mediaFormat(format: DecoderFormat): MediaFormat =
            MediaFormat.createVideoFormat(MIME, format.width, format.height).apply {
                setByteBuffer("csd-0", ByteBuffer.wrap(format.config.sps))
                setByteBuffer("csd-1", ByteBuffer.wrap(format.config.pps))
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, format.maxInputBytes)
                setInteger(MediaFormat.KEY_PRIORITY, REALTIME_PRIORITY)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
                setInteger(MediaFormat.KEY_COLOR_STANDARD, format.color.standard.key())
                setInteger(MediaFormat.KEY_COLOR_RANGE, format.color.range.key())
                setInteger(MediaFormat.KEY_COLOR_TRANSFER, format.color.transfer.key())
            }

        fun ColorStandard.key(): Int = when (this) {
            ColorStandard.BT709 -> MediaFormat.COLOR_STANDARD_BT709
        }

        fun ColorRange.key(): Int = when (this) {
            ColorRange.LIMITED -> MediaFormat.COLOR_RANGE_LIMITED
        }

        fun ColorTransfer.key(): Int = when (this) {
            ColorTransfer.SDR_VIDEO -> MediaFormat.COLOR_TRANSFER_SDR_VIDEO
        }
    }
}
