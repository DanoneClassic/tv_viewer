package dev.tvcast.protocol

import kotlinx.serialization.json.JsonObject

/**
 * The control channel message types from docs/protocol.md §2.2. These are
 * plain data classes: the JSON wire shape lives separately in
 * ControlWireDto.kt (kotlinx-serialization needs a serializable type's
 * superclass to itself be serializable with a no-arg constructor, which a
 * sealed class carrying `typeCode` is not), and [ControlFrameCodec] /
 * [ControlFrameDecoder] convert between the two with small lookup tables.
 */
sealed class ControlMessage(val typeCode: Int) {

    data class Hello(
        val protocolVersion: Int,
        val deviceId: String,
        val deviceName: String,
        val pairingToken: String? = null,
        /** ADR-007: "user" or "reconnect" as sent; null when an older sender sent none. */
        val intent: String? = null,
    ) : ControlMessage(TYPE_HELLO)

    data class Display(val width: Int, val height: Int, val refreshHz: Int)

    data class HelloAck(
        val protocolVersion: Int,
        val deviceId: String,
        val deviceName: String,
        val status: String,
        val nonce: String? = null,
        val display: Display,
        val videoCodecs: List<String>,
        val audioCodecs: List<String>,
    ) : ControlMessage(TYPE_HELLO_ACK)

    data class PairConfirm(val proof: String) : ControlMessage(TYPE_PAIR_CONFIRM)

    data class PairResult(
        val ok: Boolean,
        val pairingToken: String? = null,
        val attemptsLeft: Int,
    ) : ControlMessage(TYPE_PAIR_RESULT)

    data class VideoConfig(
        val codec: String,
        val width: Int,
        val height: Int,
        val fps: Int,
        val bitrate: Int,
    )

    data class AudioConfig(
        val codec: String,
        val sampleRate: Int,
        val channels: Int,
    )

    data class StreamStart(
        val video: VideoConfig,
        val audio: AudioConfig?,
    ) : ControlMessage(TYPE_STREAM_START)

    data class StreamStarted(val mediaPort: Int) : ControlMessage(TYPE_STREAM_STARTED)

    class StreamStop : ControlMessage(TYPE_STREAM_STOP) {
        override fun equals(other: Any?): Boolean = other is StreamStop
        override fun hashCode(): Int = TYPE_STREAM_STOP
        override fun toString(): String = "StreamStop"
    }

    class KeyframeRequest : ControlMessage(TYPE_KEYFRAME_REQUEST) {
        override fun equals(other: Any?): Boolean = other is KeyframeRequest
        override fun hashCode(): Int = TYPE_KEYFRAME_REQUEST
        override fun toString(): String = "KeyframeRequest"
    }

    data class ReceiverReport(
        val received: Int,
        val lost: Int,
        val lateFrames: Int,
        val jitterMs: Int,
        val decodeMs: Int,
    ) : ControlMessage(TYPE_RECEIVER_REPORT)

    data class StreamReconfigure(
        val codec: String,
        val width: Int,
        val height: Int,
        val fps: Int,
        val bitrate: Int,
    ) : ControlMessage(TYPE_STREAM_RECONFIGURE)

    data class Ping(val t: Long) : ControlMessage(TYPE_PING)

    data class Pong(val t: Long) : ControlMessage(TYPE_PONG)

    data class Bye(val reason: String) : ControlMessage(TYPE_BYE)

    /** A message type this decoder does not know, forwarded verbatim (§2.2: "ignored" outside the handshake). */
    data class Unknown(val code: Int, val fields: JsonObject) : ControlMessage(code)

    companion object {
        const val TYPE_HELLO = 0x01
        const val TYPE_HELLO_ACK = 0x02
        const val TYPE_PAIR_CONFIRM = 0x03
        const val TYPE_PAIR_RESULT = 0x04
        const val TYPE_STREAM_START = 0x10
        const val TYPE_STREAM_STARTED = 0x11
        const val TYPE_STREAM_STOP = 0x12
        const val TYPE_KEYFRAME_REQUEST = 0x20
        const val TYPE_RECEIVER_REPORT = 0x21
        const val TYPE_STREAM_RECONFIGURE = 0x22
        const val TYPE_PING = 0x30
        const val TYPE_PONG = 0x31
        const val TYPE_BYE = 0x7F
    }
}
