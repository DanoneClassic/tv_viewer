package dev.tvcast.protocol

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream

/**
 * HELLO `intent` (docs/protocol.md §2.2, ADR-007): "user" when the person picked this TV on the Mac,
 * "reconnect" for an automatic retry, missing from older senders. The frames are the cases of the
 * Mac side's specs/vectors/hello_intent.json, byte for byte; that file is not on this branch yet, so
 * they are inlined here and can move to the vector file once both sides share it.
 */
class HelloIntentDecodingTest {

    @ParameterizedTest(name = "{0}")
    @MethodSource("cases")
    fun `HELLO intent is decoded as sent, absent when the sender sends none`(name: String, hex: String, intent: String?, fields: String) {
        val message = (ControlFrameDecoder().feed(hexToBytes(hex)).single() as ControlDecodeResult.Ok).message

        assertThat((message as ControlMessage.Hello).intent).isEqualTo(intent)
        assertThat(actualFieldsJson(message)).isEqualTo(Json.parseToJsonElement(fields).jsonObject)
    }

    companion object {
        @JvmStatic
        fun cases(): Stream<Arguments> = Stream.of(
            Arguments.of(
                "HELLO from a connect the user asked for carries intent user",
                "00000067017b226465766963654964223a226d61632d31222c226465766963654e616d65223a224d6163426f6f6b222c22696e74656e74223a2275736572222c2270616972696e67546f6b656e223a22746f6b2d31222c2270726f746f636f6c56657273696f6e223a317d",
                "user",
                """{"protocolVersion":1,"deviceId":"mac-1","deviceName":"MacBook","pairingToken":"tok-1","intent":"user"}""",
            ),
            Arguments.of(
                "HELLO from an automatic retry carries intent reconnect",
                "0000006c017b226465766963654964223a226d61632d31222c226465766963654e616d65223a224d6163426f6f6b222c22696e74656e74223a227265636f6e6e656374222c2270616972696e67546f6b656e223a22746f6b2d31222c2270726f746f636f6c56657273696f6e223a317d",
                "reconnect",
                """{"protocolVersion":1,"deviceId":"mac-1","deviceName":"MacBook","pairingToken":"tok-1","intent":"reconnect"}""",
            ),
            Arguments.of(
                "HELLO without intent (an older sender) is decoded with no intent",
                "00000054017b226465766963654964223a226d61632d31222c226465766963654e616d65223a224d6163426f6f6b222c2270616972696e67546f6b656e223a6e756c6c2c2270726f746f636f6c56657273696f6e223a317d",
                null,
                """{"protocolVersion":1,"deviceId":"mac-1","deviceName":"MacBook","pairingToken":null}""",
            ),
            Arguments.of(
                "HELLO with intent and a field this receiver does not know ignores that field",
                "00000081017b226465766963654964223a226d61632d31222c226465766963654e616d65223a224d6163426f6f6b222c22696e74656e74223a2275736572222c2270616972696e67546f6b656e223a22746f6b2d31222c2270726f746f636f6c56657273696f6e223a312c226675747572654669656c64223a7b2278223a5b312c325d7d7d",
                "user",
                """{"protocolVersion":1,"deviceId":"mac-1","deviceName":"MacBook","pairingToken":"tok-1","intent":"user"}""",
            ),
        )
    }
}
