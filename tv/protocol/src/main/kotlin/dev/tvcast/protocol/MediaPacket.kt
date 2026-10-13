package dev.tvcast.protocol

/**
 * The two media streams carried over UDP (docs/protocol.md §3.1). The wire
 * nibble is `0` for video and `1` for audio; any other value is `bad_stream`.
 */
enum class Stream(val wireCode: Int) {
    VIDEO(0),
    AUDIO(1),
}

/**
 * Fields of a 16-byte media packet header (docs/protocol.md §3.1).
 * `sequence` wraps at 65536, `frameId` and `timestamp` are u32 (wrap at
 * 2^32); Kotlin's `Int`/`Long` merely need to be wide enough to hold the
 * unsigned range, they are not themselves unsigned types here.
 */
data class MediaPacketHeader(
    val stream: Stream,
    val keyframe: Boolean,
    val codecConfig: Boolean,
    val sequence: Int,
    val frameId: Long,
    val timestamp: Long,
    val fragmentIndex: Int,
    val fragmentCount: Int,
)

/** Stable, protocol-level error codes from specs/README.md "Error codes". */
enum class MediaDecodeError(val wireCode: String) {
    TRUNCATED("truncated"),
    BAD_VERSION("bad_version"),
    BAD_STREAM("bad_stream"),
    BAD_FRAGMENT("bad_fragment"),
}

sealed interface MediaDecodeResult {
    data class Ok(val packet: MediaPacket) : MediaDecodeResult
    data class Error(val code: MediaDecodeError) : MediaDecodeResult
}

/** A media packet: header plus its fragment payload bytes. */
class MediaPacket(val header: MediaPacketHeader, val payload: ByteArray) {

    fun encode(): ByteArray {
        val out = ByteArray(HEADER_SIZE + payload.size)
        out[0] = ((PROTOCOL_VERSION shl 4) or header.stream.wireCode).toByte()
        out[1] = encodedFlags(header).toByte()
        putU16BE(out, 2, header.sequence)
        putU32BE(out, 4, header.frameId)
        putU32BE(out, 8, header.timestamp)
        putU16BE(out, 12, header.fragmentIndex)
        putU16BE(out, 14, header.fragmentCount)
        payload.copyInto(out, HEADER_SIZE)
        return out
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is MediaPacket) return false
        return header == other.header && payload.contentEquals(other.payload)
    }

    override fun hashCode(): Int = 31 * header.hashCode() + payload.contentHashCode()

    override fun toString(): String = "MediaPacket(header=$header, payload=${payload.size} bytes)"

    companion object {
        const val HEADER_SIZE = 16
        private const val FLAG_KEYFRAME = 0x01
        private const val FLAG_CODEC_CONFIG = 0x02

        private fun encodedFlags(header: MediaPacketHeader): Int {
            var flags = 0
            if (header.keyframe) flags = flags or FLAG_KEYFRAME
            if (header.codecConfig) flags = flags or FLAG_CODEC_CONFIG
            return flags
        }

        private fun streamFor(wireCode: Int): Stream? = Stream.entries.firstOrNull { it.wireCode == wireCode }

        /**
         * The stream [bytes] belongs to, read from the first header byte only, or null when it is
         * no media datagram of this version. Lets the receive loop route a datagram to the video
         * or the audio path, which then decodes and validates it once.
         */
        fun streamOf(bytes: ByteArray): Stream? {
            if (bytes.size < HEADER_SIZE) return null
            if ((bytes[0].toInt() shr 4) and 0xF != PROTOCOL_VERSION) return null
            return streamFor(bytes[0].toInt() and 0xF)
        }

        fun decode(bytes: ByteArray): MediaDecodeResult {
            if (bytes.size < HEADER_SIZE) return MediaDecodeResult.Error(MediaDecodeError.TRUNCATED)

            val version = (bytes[0].toInt() shr 4) and 0xF
            if (version != PROTOCOL_VERSION) return MediaDecodeResult.Error(MediaDecodeError.BAD_VERSION)

            val stream = streamFor(bytes[0].toInt() and 0xF)
                ?: return MediaDecodeResult.Error(MediaDecodeError.BAD_STREAM)

            val flags = bytes[1].toInt() and 0xFF
            val fragmentIndex = readU16BE(bytes, 12)
            val fragmentCount = readU16BE(bytes, 14)
            // docs/protocol.md §3.1: "fragmentIndex < fragmentCount,
            // fragmentCount >= 1". fragmentIndex is read as an unsigned u16
            // (readU16BE never returns a negative Int), so it is always
            // >= 0; when fragmentCount is 0 that alone already makes
            // `fragmentIndex >= fragmentCount` true. A separate
            // `fragmentCount < 1` guard would therefore never fire on its
            // own and is redundant, not an independent rule to test.
            if (fragmentIndex >= fragmentCount) return MediaDecodeResult.Error(MediaDecodeError.BAD_FRAGMENT)

            val header = MediaPacketHeader(
                stream = stream,
                keyframe = flags and FLAG_KEYFRAME != 0,
                codecConfig = flags and FLAG_CODEC_CONFIG != 0,
                sequence = readU16BE(bytes, 2),
                frameId = readU32BE(bytes, 4),
                timestamp = readU32BE(bytes, 8),
                fragmentIndex = fragmentIndex,
                fragmentCount = fragmentCount,
            )
            return MediaDecodeResult.Ok(MediaPacket(header, bytes.copyOfRange(HEADER_SIZE, bytes.size)))
        }
    }
}
