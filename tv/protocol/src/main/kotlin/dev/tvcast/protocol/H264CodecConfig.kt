package dev.tvcast.protocol

/**
 * The H.264 parameter sets a decoder is configured with (MediaCodec's csd-0 and csd-1): the
 * first SPS and the first PPS of an Annex-B access unit, each behind a `00 00 00 01` start code.
 * docs/protocol.md §3.2 puts both in front of every keyframe's IDR.
 */
class H264CodecConfig(val sps: ByteArray, val pps: ByteArray) {

    override fun equals(other: Any?): Boolean =
        other is H264CodecConfig && sps.contentEquals(other.sps) && pps.contentEquals(other.pps)

    override fun hashCode(): Int = 31 * sps.contentHashCode() + pps.contentHashCode()

    override fun toString(): String = "H264CodecConfig(sps=${sps.size} bytes, pps=${pps.size} bytes)"

    companion object {
        private const val NAL_TYPE_MASK = 0x1F
        private const val NAL_SPS = 7
        private const val NAL_PPS = 8
        private val START_CODE = byteArrayOf(0, 0, 0, 1)

        /** The config carried by [accessUnit], or null when it lacks an SPS or a PPS. */
        fun from(accessUnit: ByteArray): H264CodecConfig? {
            val nals = nalUnits(accessUnit)
            val sps = nals.firstOrNull { it.type == NAL_SPS } ?: return null
            val pps = nals.firstOrNull { it.type == NAL_PPS } ?: return null
            return H264CodecConfig(sps.withStartCode(accessUnit), pps.withStartCode(accessUnit))
        }

        private class NalRange(val start: Int, val end: Int, val type: Int) {
            fun withStartCode(data: ByteArray): ByteArray = START_CODE + data.copyOfRange(start, end)
        }

        private fun nalUnits(data: ByteArray): List<NalRange> {
            val starts = payloadStarts(data)
            return starts.mapIndexedNotNull { i, start ->
                val limit = starts.getOrNull(i + 1)?.minus(SHORT_START_CODE) ?: data.size
                val end = trimTrailingZeros(data, start, limit)
                if (end > start) NalRange(start, end, data[start].toInt() and NAL_TYPE_MASK) else null
            }
        }

        /** Index right after each `00 00 01` (a 4-byte start code ends with one too). */
        private fun payloadStarts(data: ByteArray): List<Int> =
            (0..data.size - SHORT_START_CODE).filter { isShortStartCode(data, it) }.map { it + SHORT_START_CODE }

        private fun isShortStartCode(data: ByteArray, at: Int): Boolean =
            data[at] == ZERO && data[at + 1] == ZERO && data[at + 2] == ONE

        /**
         * A NAL never ends in a zero byte (its last byte holds the rbsp stop bit), so zeros
         * before the next start code are the leading zero of a 4-byte code or trailing_zero_8bits.
         */
        private fun trimTrailingZeros(data: ByteArray, start: Int, limit: Int): Int {
            var end = limit
            while (end > start && data[end - 1] == ZERO) end--
            return end
        }

        private const val SHORT_START_CODE = 3
        private const val ZERO: Byte = 0
        private const val ONE: Byte = 1
    }
}
