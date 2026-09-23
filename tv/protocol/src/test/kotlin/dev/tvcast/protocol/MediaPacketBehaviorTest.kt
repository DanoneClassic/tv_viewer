package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream as JStream

/**
 * Behaviour beyond what the golden vectors reach: full encode/decode
 * round-tripping, and the reserved-bits rule from docs/protocol.md §3.1
 * ("flags bits 2-7 reserved (sent as 0, ignored)") exercised end to end
 * rather than only on the decode side.
 */
class MediaPacketBehaviorTest {

    companion object {
        @JvmStatic
        fun headers(): JStream<MediaPacketHeader> = JStream.of(
            MediaPacketHeader(Stream.VIDEO, keyframe = false, codecConfig = false, sequence = 0, frameId = 0, timestamp = 0, fragmentIndex = 0, fragmentCount = 1),
            MediaPacketHeader(Stream.AUDIO, keyframe = true, codecConfig = true, sequence = 65535, frameId = 4294967295L, timestamp = 4294967295L, fragmentIndex = 0, fragmentCount = 1),
            MediaPacketHeader(Stream.VIDEO, keyframe = true, codecConfig = false, sequence = 1, frameId = 42, timestamp = 90000, fragmentIndex = 2, fragmentCount = 3),
            MediaPacketHeader(Stream.VIDEO, keyframe = false, codecConfig = true, sequence = 1, frameId = 42, timestamp = 90000, fragmentIndex = 65534, fragmentCount = 65535),
        )
    }

    @ParameterizedTest
    @MethodSource("headers")
    fun `encode then decode round-trips header and payload`(header: MediaPacketHeader) {
        val payload = byteArrayOf(0x00, 0x00, 0x00, 0x01.toByte(), 0xde.toByte(), 0xad.toByte())
        val packet = MediaPacket(header, payload)

        val result = MediaPacket.decode(packet.encode())

        assertThat(result).isInstanceOf(MediaDecodeResult.Ok::class.java)
        val decoded = (result as MediaDecodeResult.Ok).packet
        assertThat(decoded.header).isEqualTo(header)
        assertThat(decoded.payload).isEqualTo(payload)
    }

    @Test
    fun `reserved flag bits read on decode are not re-emitted on encode`() {
        // 0x10 = ver 1, strm video; 0xfd = flags with keyframe (bit0) plus every reserved bit set.
        val raw = hexToBytes("10fd0000000000000000000000000001")

        val decoded = (MediaPacket.decode(raw) as MediaDecodeResult.Ok).packet
        val reencoded = decoded.encode()

        assertThat(reencoded[1]).isEqualTo(0x01.toByte())
        assertThat(bytesToHex(reencoded)).isEqualTo("10010000000000000000000000000001")
    }

    @Test
    fun `empty payload encodes to exactly the 16-byte header`() {
        val header = MediaPacketHeader(Stream.VIDEO, keyframe = false, codecConfig = false, sequence = 0, frameId = 0, timestamp = 0, fragmentIndex = 0, fragmentCount = 1)
        val encoded = MediaPacket(header, ByteArray(0)).encode()
        assertThat(encoded).hasSize(MediaPacket.HEADER_SIZE)
    }

    @Test
    fun `equals and hashCode compare header and payload content, not identity`() {
        val header = MediaPacketHeader(Stream.VIDEO, keyframe = true, codecConfig = false, sequence = 1, frameId = 1, timestamp = 1, fragmentIndex = 0, fragmentCount = 1)
        val a = MediaPacket(header, byteArrayOf(1, 2, 3))
        val b = MediaPacket(header, byteArrayOf(1, 2, 3))
        val differentPayload = MediaPacket(header, byteArrayOf(1, 2, 4))
        val differentHeader = MediaPacket(header.copy(sequence = 2), byteArrayOf(1, 2, 3))

        assertThat(a).isEqualTo(b)
        assertThat(a.hashCode()).isEqualTo(b.hashCode())
        assertThat(a).isNotEqualTo(differentPayload)
        assertThat(a).isNotEqualTo(differentHeader)
        assertThat(a).isNotEqualTo("not a packet")
        assertThat(a.toString()).contains("MediaPacket").contains("3 bytes")

        // hashCode's exact formula (31 * header.hashCode() + payload.contentHashCode())
        // computed independently here (unmutated test code) against the
        // production value, so a `*`<->`/` or `+`<->`-` mutant there changes
        // the result and this assertion actually fails.
        assertThat(a.hashCode()).isEqualTo(31 * header.hashCode() + byteArrayOf(1, 2, 3).contentHashCode())
    }
}
