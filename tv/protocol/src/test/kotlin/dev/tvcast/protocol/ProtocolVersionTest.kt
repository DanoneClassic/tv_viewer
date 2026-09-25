package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** docs/protocol.md: one protocol version, carried by HELLO/HELLO_ACK (§2.2) and every media header's `v` (§3.1). */
class ProtocolVersionTest {

    @Test
    fun `this implementation speaks protocol version 1`() {
        assertThat(PROTOCOL_VERSION).isEqualTo(1)
    }

    @Test
    fun `every media header carries the protocol version in its top nibble`() {
        val header = MediaPacketHeader(Stream.AUDIO, false, false, sequence = 0, frameId = 0, timestamp = 0, fragmentIndex = 0, fragmentCount = 1)

        val encoded = MediaPacket(header, ByteArray(0)).encode()

        assertThat((encoded[0].toInt() shr 4) and 0xF).isEqualTo(PROTOCOL_VERSION)
    }
}
