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
 * `companion object` member of [ControlFrameDecoder] (see 613e8fd: decoding
 * logic must never live in a companion, hand-written or not, so it stays
 * inside PIT's mutation net). [buildJson] is called fresh on every
 * [decodeMessage] invocation rather than memoized in an object-level `val`:
 * a memoized `Json { ... }` is built exactly once, at first class access, so
 * every test after the first shares that one instance and the coverage tool
 * attributes the builder call to only whichever test happened to trigger it
 * first — mutating the builder call then survives against every other test.
 * Calling [buildJson] per decode gives every test its own attributed hit on
 * that line, at the cost of one extra (cheap, off the media hot path)
 * `Json` allocation per control message. Table-driven dispatch keeps this
 * file's cyclomatic complexity low: one map lookup instead of a 13-branch
 * `when` per message type.
 */
internal object ControlPayloadDecoding {

    fun buildJson(): Json = Json { ignoreUnknownKeys = true }

    val payloadDecoders: Map<Int, (Json, JsonObject) -> ControlMessage> = mapOf(
        ControlMessage.TYPE_HELLO to ::decodeHello,
        ControlMessage.TYPE_HELLO_ACK to ::decodeHelloAck,
        ControlMessage.TYPE_PAIR_CONFIRM to ::decodePairConfirm,
        ControlMessage.TYPE_PAIR_RESULT to ::decodePairResult,
        ControlMessage.TYPE_STREAM_START to ::decodeStreamStart,
        ControlMessage.TYPE_STREAM_STARTED to { j, o -> j.decodeFromJsonElement(StreamStartedDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_STREAM_STOP to { _, _ -> ControlMessage.StreamStop() },
        ControlMessage.TYPE_KEYFRAME_REQUEST to { _, _ -> ControlMessage.KeyframeRequest() },
        ControlMessage.TYPE_RECEIVER_REPORT to ::decodeReceiverReport,
        ControlMessage.TYPE_STREAM_RECONFIGURE to ::decodeStreamReconfigure,
        ControlMessage.TYPE_PING to { j, o -> j.decodeFromJsonElement(PingDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_PONG to { j, o -> j.decodeFromJsonElement(PongDto.serializer(), o).toMessage() },
        ControlMessage.TYPE_BYE to { j, o -> j.decodeFromJsonElement(ByeDto.serializer(), o).toMessage() },
    )

    private fun decodePairConfirm(j: Json, o: JsonObject) = j.decodeFromJsonElement(PairConfirmDto.serializer(), o).toMessage()

    private fun decodeHello(j: Json, o: JsonObject) = j.decodeFromJsonElement(HelloDto.serializer(), o).toMessage()

    private fun decodeHelloAck(j: Json, o: JsonObject) = j.decodeFromJsonElement(HelloAckDto.serializer(), o).toMessage()

    private fun decodePairResult(j: Json, o: JsonObject) = j.decodeFromJsonElement(PairResultDto.serializer(), o).toMessage()

    private fun decodeStreamStart(j: Json, o: JsonObject) = j.decodeFromJsonElement(StreamStartDto.serializer(), o).toMessage()

    private fun decodeReceiverReport(j: Json, o: JsonObject) = j.decodeFromJsonElement(ReceiverReportDto.serializer(), o).toMessage()

    private fun decodeStreamReconfigure(j: Json, o: JsonObject) = j.decodeFromJsonElement(StreamReconfigureDto.serializer(), o).toMessage()

    fun decodeMessage(typeCode: Int, payloadBytes: ByteArray): ControlDecodeResult {
        val json = buildJson()
        val element = try {
            json.parseToJsonElement(payloadBytes.toString(Charsets.UTF_8))
        } catch (e: SerializationException) {
            return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        }
        if (element !is JsonObject) return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)

        val decode = payloadDecoders[typeCode]
            ?: return ControlDecodeResult.Ok(ControlMessage.Unknown(typeCode, element))

        return try {
            ControlDecodeResult.Ok(decode(json, element))
        } catch (e: SerializationException) {
            ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        } catch (e: IllegalArgumentException) {
            ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
        }
    }
}
