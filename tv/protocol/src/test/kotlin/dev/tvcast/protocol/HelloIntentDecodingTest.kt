package dev.tvcast.protocol

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream

/**
 * HELLO `intent` (docs/protocol.md §2.2, ADR-007): "user" when the person picked this TV on the Mac,
 * "reconnect" for an automatic retry, missing from older senders. Graded on the shared
 * specs/vectors/hello_intent.json, the same file the Mac side encodes, plus one TV-only case.
 */
class HelloIntentDecodingTest {

    @ParameterizedTest(name = "{0}")
    @MethodSource("cases")
    fun `HELLO intent is decoded as sent, absent when the sender sends none`(name: String, case: JsonObject) {
        val fields = case.obj("expected").obj("decoded").obj("fields")

        val message = decodeHello(case.obj("input").string("hex"))

        assertThat(message.intent).isEqualTo(fields.stringOrNull("intent"))
        assertThat(actualFieldsJson(message)).isEqualTo(fields)
    }

    /** TV-only: a field this receiver does not know (a later sender's) is ignored, and intent still read. */
    @Test
    fun `HELLO with intent and an unknown field ignores that field`() {
        val message = decodeHello(
            "00000081017b226465766963654964223a226d61632d31222c226465766963654e616d65223a224d6163426f6f6b222c22696e74656e74223a2275736572222c2270616972696e67546f6b656e223a22746f6b2d31222c2270726f746f636f6c56657273696f6e223a312c226675747572654669656c64223a7b2278223a5b312c325d7d7d",
        )

        assertThat(message.intent).isEqualTo("user")
        assertThat(actualFieldsJson(message)).isEqualTo(
            Json.parseToJsonElement(
                """{"protocolVersion":1,"deviceId":"mac-1","deviceName":"MacBook","pairingToken":"tok-1","intent":"user"}""",
            ).jsonObject,
        )
    }

    private fun decodeHello(hex: String): ControlMessage.Hello =
        (ControlFrameDecoder().feed(hexToBytes(hex)).single() as ControlDecodeResult.Ok).message as ControlMessage.Hello

    companion object {
        @JvmStatic
        fun cases(): Stream<Arguments> =
            VectorFixtures.cases("hello_intent.json").map { Arguments.of(it.string("name"), it) }.stream()
    }
}
