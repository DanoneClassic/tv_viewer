package dev.tvcast.protocol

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

/**
 * The JSON fields of an already-encoded message, as a [JsonObject], so tests
 * can compare *parsed values* against a vector's `expected.decoded.fields`
 * (specs/README.md: vectors are graded on parsed values, not raw bytes).
 */
fun actualFieldsJson(message: ControlMessage): JsonObject {
    val frame = ControlFrameCodec.encode(message)
    val payload = frame.copyOfRange(ControlFrameCodec.FRAME_HEADER_SIZE, frame.size)
    return ControlFrameCodec.json.parseToJsonElement(payload.toString(Charsets.UTF_8)).jsonObject
}
