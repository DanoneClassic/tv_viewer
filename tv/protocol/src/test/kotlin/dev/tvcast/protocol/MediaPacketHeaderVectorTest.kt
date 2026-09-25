package dev.tvcast.protocol

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream
import org.junit.jupiter.params.provider.Arguments

/**
 * Drives dev.tvcast.protocol.MediaPacket.decode directly from the golden
 * vectors in specs/vectors/media_header.json (docs/protocol.md §3.1), so the
 * TV side is tested against the same fixture the Mac side (T1.2) will use.
 */
class MediaPacketHeaderVectorTest {

    companion object {
        @JvmStatic
        fun cases(): Stream<Arguments> =
            VectorFixtures.cases("media_header.json").map { Arguments.of(it.string("name"), it) }.stream()
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("cases")
    fun `matches vector`(name: String, case: JsonObject) {
        val hex = case.obj("input").string("hex")
        val bytes = hexToBytes(hex)

        val result = MediaPacket.decode(bytes)
        val expected = case.obj("expected")

        val expectedError = expected.stringOrNull("error")
        if (expectedError != null) {
            assertThat(result).isInstanceOf(MediaDecodeResult.Error::class.java)
            val error = result as MediaDecodeResult.Error
            assertThat(error.code.wireCode).isEqualTo(expectedError)
        } else {
            assertThat(result).isInstanceOf(MediaDecodeResult.Ok::class.java)
            val packet = (result as MediaDecodeResult.Ok).packet
            val decoded = expected.obj("decoded")

            val expectedStream = if (decoded["strm"]!!.jsonPrimitive.int == 0) dev.tvcast.protocol.Stream.VIDEO else dev.tvcast.protocol.Stream.AUDIO
            assertThat(packet.header.stream).isEqualTo(expectedStream)
            assertThat(packet.header.sequence).isEqualTo(decoded["sequence"]!!.jsonPrimitive.int)
            assertThat(packet.header.frameId).isEqualTo(decoded["frameId"]!!.jsonPrimitive.long)
            assertThat(packet.header.timestamp).isEqualTo(decoded["timestamp"]!!.jsonPrimitive.long)
            assertThat(packet.header.fragmentIndex).isEqualTo(decoded["fragmentIndex"]!!.jsonPrimitive.int)
            assertThat(packet.header.fragmentCount).isEqualTo(decoded["fragmentCount"]!!.jsonPrimitive.int)
            assertThat(packet.header.keyframe).isEqualTo(decoded["keyframe"]!!.jsonPrimitive.boolean)
            assertThat(packet.header.codecConfig).isEqualTo(decoded["codecConfig"]!!.jsonPrimitive.boolean)
            assertThat(bytesToHex(packet.payload)).isEqualTo(decoded.string("payload"))
        }
    }
}

private val kotlinx.serialization.json.JsonPrimitive.int: Int get() = content.toInt()
private val kotlinx.serialization.json.JsonPrimitive.long: Long get() = content.toLong()
private val kotlinx.serialization.json.JsonPrimitive.boolean: Boolean get() = content.toBoolean()

fun hexToBytes(hex: String): ByteArray {
    check(hex.length % 2 == 0) { "Odd-length hex string: $hex" }
    return ByteArray(hex.length / 2) { i ->
        hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
    }
}

fun bytesToHex(bytes: ByteArray): String =
    bytes.joinToString(separator = "") { "%02x".format(it) }
