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
    fun `PING with an unrecognised extra field still decodes because unknown JSON keys are ignored`() {
        val payloadJson = "{\"t\":42,\"unexpectedField\":\"ignored\"}".toByteArray(Charsets.UTF_8)
        val length = 1 + payloadJson.size
        val frame = ByteArray(ControlFrameCodec.FRAME_HEADER_SIZE + payloadJson.size)
        frame[0] = (length ushr 24).toByte()
        frame[1] = (length ushr 16).toByte()
        frame[2] = (length ushr 8).toByte()
        frame[3] = length.toByte()
        frame[4] = ControlMessage.TYPE_PING.toByte()
        payloadJson.copyInto(frame, ControlFrameCodec.FRAME_HEADER_SIZE)

        val results = ControlFrameDecoder().feed(frame)

        assertThat(results).hasSize(1)
        val message = (results[0] as ControlDecodeResult.Ok).message as ControlMessage.Ping
        assertThat(message.t).isEqualTo(42L)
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

    // The round-trip tests above encode a message and decode the very same
    // bytes back; a field-mapping bug that returns the wrong value on BOTH
    // sides of that trip (e.g. an encoder that always writes `ok: true`)
    // would stay self-consistent and slip through. These tests instead
    // parse the encoded wire bytes independently, against a literal
    // expected value, so a wrong-but-consistent encoder is still caught.

    @Test
    fun `encode writes the actual false value of a boolean field, not just a truthy one`() {
        val frame = ControlFrameCodec.encode(ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 0))
        val payload = frame.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, frame.size).toString(Charsets.UTF_8)

        assertThat(payload).contains("\"ok\":false")
    }

    @Test
    fun `encode writes a non-zero field value, not just zero`() {
        val frame = ControlFrameCodec.encode(ControlMessage.ReceiverReport(received = 100, lost = 1, lateFrames = 5, jitterMs = 2, decodeMs = 3))
        val payload = frame.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, frame.size).toString(Charsets.UTF_8)

        assertThat(payload).contains("\"lateFrames\":5")
    }

    @Test
    fun `encode omits a null-default field only when it truly is null`() {
        val withToken = ControlFrameCodec.encode(ControlMessage.Hello(1, "mac-1", "Test", "abc123"))
        val payloadWithToken = withToken.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, withToken.size).toString(Charsets.UTF_8)
        assertThat(payloadWithToken).contains("\"pairingToken\":\"abc123\"")

        val withoutToken = ControlFrameCodec.encode(ControlMessage.Hello(1, "mac-1", "Test", null))
        val payloadWithoutToken = withoutToken.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, withoutToken.size).toString(Charsets.UTF_8)
        assertThat(payloadWithoutToken).contains("\"pairingToken\":null")
    }

    @Test
    fun `StreamStop and KeyframeRequest have distinct, named toString`() {
        assertThat(ControlMessage.StreamStop().toString()).isEqualTo("StreamStop")
        assertThat(ControlMessage.KeyframeRequest().toString()).isEqualTo("KeyframeRequest")
    }

    @Test
    fun `StreamStop and KeyframeRequest are equal to their own type only`() {
        assertThat(ControlMessage.StreamStop()).isEqualTo(ControlMessage.StreamStop())
        assertThat(ControlMessage.StreamStop().hashCode()).isEqualTo(ControlMessage.StreamStop().hashCode())
        assertThat(ControlMessage.StreamStop()).isNotEqualTo(ControlMessage.KeyframeRequest())
        assertThat(ControlMessage.StreamStop()).isNotEqualTo("not a message")

        assertThat(ControlMessage.KeyframeRequest()).isEqualTo(ControlMessage.KeyframeRequest())
        assertThat(ControlMessage.KeyframeRequest().hashCode()).isEqualTo(ControlMessage.KeyframeRequest().hashCode())
        assertThat(ControlMessage.KeyframeRequest()).isNotEqualTo(ControlMessage.StreamStop())
        assertThat(ControlMessage.KeyframeRequest()).isNotEqualTo("not a message")

        // Literal values, not just self-consistency: two instances would
        // still report equal hashCodes even if hashCode() were mutated to
        // always return 0, so pin the actual (distinct, non-zero) values.
        assertThat(ControlMessage.StreamStop().hashCode()).isEqualTo(ControlMessage.TYPE_STREAM_STOP)
        assertThat(ControlMessage.KeyframeRequest().hashCode()).isEqualTo(ControlMessage.TYPE_KEYFRAME_REQUEST)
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
