package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * The receive loop routes each datagram to the video or the audio path by its stream nibble
 * (docs/protocol.md §3.1) without decoding it twice. Only the first header byte and the length
 * decide; the path the datagram is routed to validates everything else.
 */
class MediaStreamPeekTest {

    @ParameterizedTest(name = "{0} ({1} bytes) -> {2}")
    @CsvSource(
        "10, 16, VIDEO",
        "11, 16, AUDIO",
        "11, 1200, AUDIO",
        "11, 15, NONE",
        "21, 16, NONE",
        "01, 16, NONE",
        "12, 16, NONE",
        "1f, 16, NONE",
    )
    fun `a datagram belongs to the stream named by its header`(firstByteHex: String, size: Int, expected: String) {
        val datagram = ByteArray(size).also { it[0] = firstByteHex.toInt(16).toByte() }

        val stream = MediaPacket.streamOf(datagram)

        assertThat(stream?.name ?: "NONE").isEqualTo(expected)
    }
}
