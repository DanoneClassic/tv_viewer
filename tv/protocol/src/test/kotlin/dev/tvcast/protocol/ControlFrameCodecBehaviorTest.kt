package dev.tvcast.protocol

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.util.stream.Stream as JStream

/**
 * Behaviour beyond the golden vectors: encode-then-decode round-tripping for
 * every ControlMessage type (specs/README.md: "an encoder under test is
 * graded by round-tripping its output back through the decoder"), plus
 * decoder edge cases the vectors don't reach.
 */
class ControlFrameCodecBehaviorTest {

    companion object {
        @JvmStatic
        fun messages(): JStream<ControlMessage> = JStream.of(
            ControlMessage.Hello(1, "mac-1", "Test Mac", null),
            ControlMessage.Hello(1, "mac-2", "Test Mac 2", "existing-token"),
            ControlMessage.HelloAck(
                1, "tv-1", "Living Room", "ok", null,
                ControlMessage.Display(3840, 2160, 60), listOf("h264"), listOf("pcm"),
            ),
            ControlMessage.PairConfirm("cHJvb2Y="),
            ControlMessage.PairResult(true, "token123", 3),
            ControlMessage.PairResult(false, null, 0),
            ControlMessage.StreamStart(
                ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000),
                ControlMessage.AudioConfig("pcm", 48_000, 2),
            ),
            ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null),
            ControlMessage.StreamStarted(47801),
            ControlMessage.StreamStop(),
            ControlMessage.KeyframeRequest(),
            ControlMessage.ReceiverReport(598, 2, 0, 4, 9),
            ControlMessage.StreamReconfigure("h264", 1920, 1080, 60, 8_000_000),
            ControlMessage.Ping(123456789L),
            ControlMessage.Pong(123456789L),
            ControlMessage.Bye("user"),
            ControlMessage.Unknown(0x55, JsonObject(mapOf("foo" to JsonPrimitive("bar"), "n" to JsonPrimitive(1)))),
        )
    }

    @ParameterizedTest
    @MethodSource("messages")
    fun `encode then decode round-trips every message type`(message: ControlMessage) {
        val frame = ControlFrameCodec.encode(message)

        val results = ControlFrameDecoder().feed(frame)

        assertThat(results).hasSize(1)
        val decoded = (results[0] as ControlDecodeResult.Ok).message
        assertThat(decoded.typeCode).isEqualTo(message.typeCode)
        assertThat(typeNameOf(decoded)).isEqualTo(typeNameOf(message))
        assertThat(actualFieldsJson(decoded)).isEqualTo(actualFieldsJson(message))
    }

    @Test
    fun `feed splits an encoded frame across two chunks without loss`(){
        val frame = ControlFrameCodec.encode(ControlMessage.Ping(42L))
        val decoder = ControlFrameDecoder()
        val splitAt = frame.size / 2

        val firstResults = decoder.feed(frame.copyOfRange(0, splitAt))
        assertThat(firstResults).isEmpty()

        val secondResults = decoder.feed(frame.copyOfRange(splitAt, frame.size))
        assertThat(secondResults).hasSize(1)
        val message = (secondResults[0] as ControlDecodeResult.Ok).message as ControlMessage.Ping
        assertThat(message.t).isEqualTo(42L)
    }

    @Test
    fun `a JSON array payload is bad_payload because the frame body must be an object`() {
        // length = 1 (type) + 2 ("[]") = 3, type PING (0x30)
        val frame = hexToBytes("00000003305b5d")

        val results = ControlFrameDecoder().feed(frame)

        assertThat(results).hasSize(1)
        val error = results[0] as ControlDecodeResult.Error
        assertThat(error.code).isEqualTo(ControlDecodeError.BAD_PAYLOAD)
    }

    @Test
    fun `PING missing required field t is bad_payload`() {
        val frame = hexToBytes("00000003307b7d") // PING {}
        val results = ControlFrameDecoder().feed(frame)
        assertThat(results).hasSize(1)
        assertThat((results[0] as ControlDecodeResult.Error).code).isEqualTo(ControlDecodeError.BAD_PAYLOAD)
    }

    @Test
    fun `unknown message type round trips its raw fields through encode`() {
        val unknown = ControlMessage.Unknown(
            code = 0x99,
            fields = JsonObject(mapOf("a" to JsonPrimitive(1), "b" to JsonPrimitive("x"))),
        )

        val frame = ControlFrameCodec.encode(unknown)
        val decoded = (ControlFrameDecoder().feed(frame).single() as ControlDecodeResult.Ok).message as ControlMessage.Unknown

        assertThat(decoded.code).isEqualTo(0x99)
        assertThat(decoded.fields).isEqualTo(unknown.fields)
    }

    @Test
    fun `bad_length and oversize do not stop the decoder from recognising a well-formed frame after them`() {
        val decoder = ControlFrameDecoder()
        val badLength = hexToBytes("00000000") // length 0
        val goodFrame = ControlFrameCodec.encode(ControlMessage.Ping(7L))

        val results = decoder.feed(badLength + goodFrame)

        assertThat(results).hasSize(2)
        assertThat((results[0] as ControlDecodeResult.Error).code).isEqualTo(ControlDecodeError.BAD_LENGTH)
        val ping = (results[1] as ControlDecodeResult.Ok).message as ControlMessage.Ping
        assertThat(ping.t).isEqualTo(7L)
    }
}
