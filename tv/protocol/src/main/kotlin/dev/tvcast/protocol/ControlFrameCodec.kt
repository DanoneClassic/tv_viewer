package dev.tvcast.protocol

import kotlin.reflect.KClass
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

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

    internal val json = buildJson()

    // `Json { ... }` is an inline function, so isolating the builder call
    // in a real (non-inline) function gives PIT's coverage/kill tracking a
    // proper call boundary to attribute to, rather than a synthetic
    // "json$lambda$0" that Kotlin/PIT sometimes mis-tracks across forked
    // mutant JVMs (see reports/mutation/equivalent.md history on this branch).
    private fun buildJson(): Json = Json { encodeDefaults = true }

    // Table-driven so `encode` stays a single lookup instead of a 14-way
    // `when` (keeps cyclomatic complexity low, skill `mutation-hardening`).
    private val payloadEncoders: Map<KClass<out ControlMessage>, (ControlMessage) -> String> = mapOf(
        ControlMessage.Hello::class to { m -> json.encodeToString(HelloDto.serializer(), HelloDto.from(m as ControlMessage.Hello)) },
        ControlMessage.HelloAck::class to { m -> json.encodeToString(HelloAckDto.serializer(), HelloAckDto.from(m as ControlMessage.HelloAck)) },
        ControlMessage.PairConfirm::class to { m -> json.encodeToString(PairConfirmDto.serializer(), PairConfirmDto.from(m as ControlMessage.PairConfirm)) },
        ControlMessage.PairResult::class to { m -> json.encodeToString(PairResultDto.serializer(), PairResultDto.from(m as ControlMessage.PairResult)) },
        ControlMessage.StreamStart::class to { m -> json.encodeToString(StreamStartDto.serializer(), StreamStartDto.from(m as ControlMessage.StreamStart)) },
        ControlMessage.StreamStarted::class to { m -> json.encodeToString(StreamStartedDto.serializer(), StreamStartedDto.from(m as ControlMessage.StreamStarted)) },
        ControlMessage.StreamStop::class to { _ -> "{}" },
        ControlMessage.KeyframeRequest::class to { _ -> "{}" },
        ControlMessage.ReceiverReport::class to { m -> json.encodeToString(ReceiverReportDto.serializer(), ReceiverReportDto.from(m as ControlMessage.ReceiverReport)) },
        ControlMessage.StreamReconfigure::class to { m -> json.encodeToString(StreamReconfigureDto.serializer(), StreamReconfigureDto.from(m as ControlMessage.StreamReconfigure)) },
        ControlMessage.Ping::class to { m -> json.encodeToString(PingDto.serializer(), PingDto.from(m as ControlMessage.Ping)) },
        ControlMessage.Pong::class to { m -> json.encodeToString(PongDto.serializer(), PongDto.from(m as ControlMessage.Pong)) },
        ControlMessage.Bye::class to { m -> json.encodeToString(ByeDto.serializer(), ByeDto.from(m as ControlMessage.Bye)) },
        ControlMessage.Unknown::class to { m -> json.encodeToString(JsonObject.serializer(), (m as ControlMessage.Unknown).fields) },
    )

    fun encode(message: ControlMessage): ByteArray {
        val encodePayload = payloadEncoders[message::class]
            ?: error("No JSON encoder registered for ${message::class.simpleName}")
        val payloadBytes = encodePayload(message).encodeToByteArray()

        val frame = ByteArray(FRAME_HEADER_SIZE + payloadBytes.size)
        putU32BE(frame, 0, (TYPE_BYTE_SIZE + payloadBytes.size).toLong())
        frame[4] = message.typeCode.toByte()
        payloadBytes.copyInto(frame, FRAME_HEADER_SIZE)
        return frame
    }

    internal const val FRAME_HEADER_SIZE = 5 // 4-byte length + 1-byte type
    internal const val TYPE_BYTE_SIZE = 1
    internal const val MAX_LENGTH = 65536L
}
