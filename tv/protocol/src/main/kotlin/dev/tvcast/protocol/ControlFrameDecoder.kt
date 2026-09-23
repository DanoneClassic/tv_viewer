package dev.tvcast.protocol

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

private const val LENGTH_FIELD_SIZE = 4

/**
 * Streaming decoder for the control channel (docs/protocol.md §2.1). One TCP
 * read may contain part of a frame (even a split length header), several
 * frames, or a complete frame plus the start of the next one, so state
 * (unconsumed bytes) is kept across [feed] calls.
 */
class ControlFrameDecoder {

    private var buffer: ByteArray = ByteArray(0)

    /**
     * Feeds one chunk (one TCP read) and returns every frame that became
     * complete as a result, in arrival order. A trailing partial frame is
     * kept for the next call and yields nothing yet.
     */
    fun feed(chunk: ByteArray): List<ControlDecodeResult> {
        buffer = buffer + chunk
        val results = mutableListOf<ControlDecodeResult>()
        var offset = 0

        while (true) {
            val lengthFieldEnd = offset + LENGTH_FIELD_SIZE
            if (buffer.size < lengthFieldEnd) break

            val declaredLength = readU32BE(buffer, offset)
            if (declaredLength == 0L) {
                results += ControlDecodeResult.Error(ControlDecodeError.BAD_LENGTH)
                offset = lengthFieldEnd
                continue
            }
            if (declaredLength > ControlFrameCodec.MAX_LENGTH) {
                results += ControlDecodeResult.Error(ControlDecodeError.OVERSIZE)
                offset = lengthFieldEnd
                continue
            }

            val frameEnd = lengthFieldEnd + declaredLength.toInt()
            if (buffer.size < frameEnd) break // rest of the frame has not arrived yet

            val typeCode = buffer[lengthFieldEnd].toInt() and 0xFF
            val payload = buffer.copyOfRange(lengthFieldEnd + 1, frameEnd)
            results += ControlPayloadDecoding.decodeMessage(typeCode, payload)
            offset = frameEnd
        }

        buffer = buffer.copyOfRange(offset, buffer.size)
        return results
    }
}

/**
 * Per-message-type JSON decoding, kept as a top-level object rather than a
 * `companion object` member of [ControlFrameDecoder]: a companion-nested
 * `Json { ... }` builder call was found to survive PIT mutation even after
 * being isolated in its own function (unlike the identical pattern in the
 * top-level `object` [ControlFrameCodec]), a Kotlin/PIT quirk specific to
 * companion objects. Table-driven dispatch keeps this file's cyclomatic
 * complexity low: one map lookup instead of a 13-branch `when` per message
 * type.
 */
private object ControlPayloadDecoding {

    val json = buildJson()

    fun buildJson(): Json = Json { ignoreUnknownKeys = true }

    val payloadDecoders: Map<Int, (JsonObject) -> ControlMessage> = mapOf(
        ControlMessage.TYPE_HELLO to ::decodeHello,
        ControlMessage.TYPE_HELLO_ACK to ::decodeHelloAck,
        ControlMessage.TYPE_PAIR_CONFIRM to ::decodePairConfirm,
        ControlMessage.TYPE_PAIR_RESULT to ::decodePairResult,
        ControlMessage.TYPE_STREAM_START to ::decodeStreamStart,
        ControlMessage.TYPE_STREAM_STARTED to { o -> json.decodeFromJsonElement(StreamStartedDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_STREAM_STOP to { _ -> ControlMessage.StreamStop() },
        ControlMessage.TYPE_KEYFRAME_REQUEST to { _ -> ControlMessage.KeyframeRequest() },
        ControlMessage.TYPE_RECEIVER_REPORT to ::decodeReceiverReport,
        ControlMessage.TYPE_STREAM_RECONFIGURE to ::decodeStreamReconfigure,
        ControlMessage.TYPE_PING to { o -> json.decodeFromJsonElement(PingDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_PONG to { o -> json.decodeFromJsonElement(PongDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_BYE to { o -> json.decodeFromJsonElement(ByeDto.serializer(), o).toMessage() },
    )

    private fun decodePairConfirm(o: JsonObject) = json.decodeFromJsonElement(PairConfirmDto.serializer(), o).toMessage()

    private fun decodeHello(o: JsonObject) = json.decodeFromJsonElement(HelloDto.serializer(), o).toMessage()

    private fun decodeHelloAck(o: JsonObject) = json.decodeFromJsonElement(HelloAckDto.serializer(), o).toMessage()

    private fun decodePairResult(o: JsonObject) = json.decodeFromJsonElement(PairResultDto.serializer(), o).toMessage()

    private fun decodeStreamStart(o: JsonObject) = json.decodeFromJsonElement(StreamStartDto.serializer(), o).toMessage()

    private fun decodeReceiverReport(o: JsonObject) = json.decodeFromJsonElement(ReceiverReportDto.serializer(), o).toMessage()

    private fun decodeStreamReconfigure(o: JsonObject) = json.decodeFromJsonElement(StreamReconfigureDto.serializer(), o).toMessage()

    fun decodeMessage(typeCode: Int, payloadBytes: ByteArray): ControlDecodeResult {
        val element = try {
            json.parseToJsonElement(payloadBytes.toString(Charsets.UTF_8))
        } catch (e: SerializationException) {
            return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        }
        if (element !is JsonObject) return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)

        val decode = payloadDecoders[typeCode]
            ?: return ControlDecodeResult.Ok(ControlMessage.Unknown(typeCode, element))

        return try {
            ControlDecodeResult.Ok(decode(element))
        } catch (e: SerializationException) {
            ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        } catch (e: IllegalArgumentException) {
            ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        }
    }
}
