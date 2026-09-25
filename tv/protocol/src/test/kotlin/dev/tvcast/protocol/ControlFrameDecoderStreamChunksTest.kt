package dev.tvcast.protocol

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream

/**
 * Drives ControlFrameDecoder.feed from the `stream_chunks` cases in
 * specs/vectors/control_frames.json: a byte stream delivered as several
 * separate chunks (simulating separate TCP reads), including a split inside
 * the 4-byte length header itself (docs/protocol.md §2.1).
 */
class ControlFrameDecoderStreamChunksTest {

    companion object {
        @JvmStatic
        fun cases(): Stream<Arguments> =
            VectorFixtures.streamChunkCases("control_frames.json").map { Arguments.of(it.string("name"), it) }.stream()
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("cases")
    fun `matches vector`(name: String, case: JsonObject) {
        val chunks = case.obj("input")["chunks"]!!.jsonArray.map { hexToBytes(it.jsonPrimitive.content) }
        val decoder = ControlFrameDecoder()

        val results = chunks.flatMap { decoder.feed(it) }

        val expectedDecoded = case.obj("expected")["decoded"]!!.jsonArray.map { it.jsonObject }
        assertThat(results).hasSize(expectedDecoded.size)
        results.zip(expectedDecoded).forEach { (result, expectedMessage) ->
            assertThat(result).isInstanceOf(ControlDecodeResult.Ok::class.java)
            val message = (result as ControlDecodeResult.Ok).message
            assertThat(message.typeCode).isEqualTo(expectedMessage["typeCode"]!!.jsonPrimitive.content.toInt())
            assertThat(typeNameOf(message)).isEqualTo(expectedMessage.string("type"))
            assertThat(actualFieldsJson(message)).isEqualTo(expectedMessage.obj("fields"))
        }
    }
}
