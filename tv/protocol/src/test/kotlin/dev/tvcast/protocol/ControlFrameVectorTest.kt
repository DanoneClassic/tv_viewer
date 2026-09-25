package dev.tvcast.protocol

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream

/**
 * Drives dev.tvcast.protocol.ControlFrameDecoder directly from the
 * single-frame `cases` in specs/vectors/control_frames.json
 * (docs/protocol.md §2.1-2.2). See ControlFrameDecoderStreamChunksTest for
 * the `stream_chunks` (partial-read) cases in the same file.
 */
class ControlFrameVectorTest {

    companion object {
        @JvmStatic
        fun cases(): Stream<Arguments> =
            VectorFixtures.cases("control_frames.json").map { Arguments.of(it.string("name"), it) }.stream()
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("cases")
    fun `matches vector`(name: String, case: JsonObject) {
        val bytes = hexToBytes(case.obj("input").string("hex"))
        val results = ControlFrameDecoder().feed(bytes)
        val expected = case.obj("expected")

        val expectedError = expected.stringOrNull("error")
        when {
            expectedError != null -> {
                assertThat(results).hasSize(1)
                val error = results[0] as ControlDecodeResult.Error
                assertThat(error.code.wireCode).isEqualTo(expectedError)
            }
            expected["headerAccepted"] != null -> {
                // Only the 4-byte length header was given; the decoder must
                // not report an error from the header alone, and must wait
                // for the rest of the frame instead of emitting a result.
                assertThat(results).isEmpty()
            }
            else -> {
                assertThat(results).hasSize(1)
                val message = (results[0] as ControlDecodeResult.Ok).message
                val decoded = expected.obj("decoded")
                assertThat(message.typeCode).isEqualTo(decoded["typeCode"]!!.jsonPrimitive.content.toInt())
                assertThat(typeNameOf(message)).isEqualTo(decoded.string("type"))
                assertThat(actualFieldsJson(message)).isEqualTo(decoded.obj("fields"))
            }
        }
    }
}
