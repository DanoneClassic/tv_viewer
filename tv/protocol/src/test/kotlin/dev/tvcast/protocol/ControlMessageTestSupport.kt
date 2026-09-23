package dev.tvcast.protocol

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject

/** Shared helpers for tests that compare decoded/encoded [ControlMessage]s against the vectors. */

fun typeNameOf(message: ControlMessage): String = when (message) {
    is ControlMessage.Hello -> "HELLO"
    is ControlMessage.HelloAck -> "HELLO_ACK"
    is ControlMessage.PairConfirm -> "PAIR_CONFIRM"
    is ControlMessage.PairResult -> "PAIR_RESULT"
    is ControlMessage.StreamStart -> "STREAM_START"
    is ControlMessage.StreamStarted -> "STREAM_STARTED"
    is ControlMessage.StreamStop -> "STREAM_STOP"
    is ControlMessage.KeyframeRequest -> "KEYFRAME_REQUEST"
    is ControlMessage.ReceiverReport -> "RECEIVER_REPORT"
    is ControlMessage.StreamReconfigure -> "STREAM_RECONFIGURE"
    is ControlMessage.Ping -> "PING"
    is ControlMessage.Pong -> "PONG"
    is ControlMessage.Bye -> "BYE"
    is ControlMessage.Unknown -> "UNKNOWN"
}

private val testJson = Json

/**
 * The JSON fields of an already-encoded message, as a [JsonObject], so tests
 * can compare *parsed values* against a vector's `expected.decoded.fields`
 * (specs/README.md: vectors are graded on parsed values, not raw bytes).
 * Parsed here with kotlinx-serialization (test-only; :protocol's own
 * production code uses its hand-rolled JsonParser, see JsonValue.kt) purely
 * as a convenient, independent JSON reader for assertions.
 */
fun actualFieldsJson(message: ControlMessage): JsonObject {
    val frame = ControlFrameCodec.encode(message)
    val payload = frame.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, frame.size)
    return testJson.parseToJsonElement(payload.toString(Charsets.UTF_8)).jsonObject
}
