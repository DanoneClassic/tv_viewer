package dev.tvcast.protocol

import kotlin.reflect.KClass

/** Stable, protocol-level error codes from specs/README.md "Error codes". */
enum class ControlDecodeError(val wireCode: String) {
    BAD_LENGTH("bad_length"),
    OVERSIZE("oversize"),
    BAD_PAYLOAD("bad_payload"),
}

sealed interface ControlDecodeResult {
    data class Ok(val message: ControlMessage) : ControlDecodeResult
    data class Error(val code: ControlDecodeError) : ControlDecodeResult
}

/**
 * Encodes a [ControlMessage] into a full control-channel frame
 * (docs/protocol.md §2.1: 4-byte big-endian length, 1-byte type, UTF-8 JSON
 * payload). Decoding lives in [ControlFrameDecoder], which must cope with
 * partial reads; a single frame is just the degenerate case of feeding all
 * of its bytes at once.
 */
object ControlFrameCodec {

    // Table-driven so `encode` stays a single lookup instead of a 14-way
    // `when` (keeps cyclomatic complexity low, skill `mutation-hardening`).
    private val payloadEncoders: Map<KClass<out ControlMessage>, (ControlMessage) -> JsonValue> = mapOf(
        ControlMessage.Hello::class to { m -> encodeHello(m as ControlMessage.Hello) },
        ControlMessage.HelloAck::class to { m -> encodeHelloAck(m as ControlMessage.HelloAck) },
        ControlMessage.PairConfirm::class to { m -> jsonObjOf("proof" to jsonOf((m as ControlMessage.PairConfirm).proof)) },
        ControlMessage.PairResult::class to { m -> encodePairResult(m as ControlMessage.PairResult) },
        ControlMessage.StreamStart::class to { m -> encodeStreamStart(m as ControlMessage.StreamStart) },
        ControlMessage.StreamStarted::class to { m -> jsonObjOf("mediaPort" to jsonOf((m as ControlMessage.StreamStarted).mediaPort)) },
        ControlMessage.StreamStop::class to { _ -> EMPTY_OBJECT },
        ControlMessage.KeyframeRequest::class to { _ -> EMPTY_OBJECT },
        ControlMessage.ReceiverReport::class to { m -> encodeReceiverReport(m as ControlMessage.ReceiverReport) },
        ControlMessage.StreamReconfigure::class to { m -> encodeStreamReconfigure(m as ControlMessage.StreamReconfigure) },
        ControlMessage.Ping::class to { m -> jsonObjOf("t" to jsonOf((m as ControlMessage.Ping).t)) },
        ControlMessage.Pong::class to { m -> jsonObjOf("t" to jsonOf((m as ControlMessage.Pong).t)) },
        ControlMessage.Bye::class to { m -> jsonObjOf("reason" to jsonOf((m as ControlMessage.Bye).reason)) },
        ControlMessage.Unknown::class to { m -> (m as ControlMessage.Unknown).fields },
    )

    fun encode(message: ControlMessage): ByteArray {
        val encodePayload = payloadEncoders[message::class]
            ?: error("No JSON encoder registered for ${message::class.simpleName}")
        val payloadBytes = JsonWriter.write(encodePayload(message)).encodeToByteArray()

        val frame = ByteArray(FRAME_HEADER_SIZE + payloadBytes.size)
        putU32BE(frame, 0, (TYPE_BYTE_SIZE + payloadBytes.size).toLong())
        frame[4] = message.typeCode.toByte()
        payloadBytes.copyInto(frame, FRAME_HEADER_SIZE)
        return frame
    }

    private fun encodeHello(m: ControlMessage.Hello): JsonValue = jsonObjOf(
        "protocolVersion" to jsonOf(m.protocolVersion),
        "deviceId" to jsonOf(m.deviceId),
        "deviceName" to jsonOf(m.deviceName),
        "pairingToken" to jsonOfNullable(m.pairingToken),
    )

    private fun encodeDisplay(d: ControlMessage.Display): JsonValue = jsonObjOf(
        "width" to jsonOf(d.width),
        "height" to jsonOf(d.height),
        "refreshHz" to jsonOf(d.refreshHz),
    )

    private fun encodeHelloAck(m: ControlMessage.HelloAck): JsonValue = jsonObjOf(
        "protocolVersion" to jsonOf(m.protocolVersion),
        "deviceId" to jsonOf(m.deviceId),
        "deviceName" to jsonOf(m.deviceName),
        "status" to jsonOf(m.status),
        "nonce" to jsonOfNullable(m.nonce),
        "display" to encodeDisplay(m.display),
        "videoCodecs" to jsonArrayOfStrings(m.videoCodecs),
        "audioCodecs" to jsonArrayOfStrings(m.audioCodecs),
    )

    private fun encodePairResult(m: ControlMessage.PairResult): JsonValue = jsonObjOf(
        "ok" to jsonOf(m.ok),
        "pairingToken" to jsonOfNullable(m.pairingToken),
        "attemptsLeft" to jsonOf(m.attemptsLeft),
    )

    private fun encodeVideoConfig(c: ControlMessage.VideoConfig): JsonValue = jsonObjOf(
        "codec" to jsonOf(c.codec),
        "width" to jsonOf(c.width),
        "height" to jsonOf(c.height),
        "fps" to jsonOf(c.fps),
        "bitrate" to jsonOf(c.bitrate),
    )

    private fun encodeAudioConfig(c: ControlMessage.AudioConfig): JsonValue = jsonObjOf(
        "codec" to jsonOf(c.codec),
        "sampleRate" to jsonOf(c.sampleRate),
        "channels" to jsonOf(c.channels),
    )

    private fun encodeStreamStart(m: ControlMessage.StreamStart): JsonValue = jsonObjOf(
        "video" to encodeVideoConfig(m.video),
        "audio" to (m.audio?.let { encodeAudioConfig(it) } ?: JsonValue.Null),
    )

    private fun encodeReceiverReport(m: ControlMessage.ReceiverReport): JsonValue = jsonObjOf(
        "received" to jsonOf(m.received),
        "lost" to jsonOf(m.lost),
        "lateFrames" to jsonOf(m.lateFrames),
        "jitterMs" to jsonOf(m.jitterMs),
        "decodeMs" to jsonOf(m.decodeMs),
    )

    private fun encodeStreamReconfigure(m: ControlMessage.StreamReconfigure): JsonValue = jsonObjOf(
        "codec" to jsonOf(m.codec),
        "width" to jsonOf(m.width),
        "height" to jsonOf(m.height),
        "fps" to jsonOf(m.fps),
        "bitrate" to jsonOf(m.bitrate),
    )

    private val EMPTY_OBJECT = JsonValue.Obj(emptyMap())

    internal const val FRAME_HEADER_SIZE = 5 // 4-byte length + 1-byte type
    internal const val TYPE_BYTE_SIZE = 1
    internal const val MAX_LENGTH = 65536L
}
