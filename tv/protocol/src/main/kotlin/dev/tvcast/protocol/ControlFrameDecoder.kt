package dev.tvcast.protocol

import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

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
            results += decodeMessage(typeCode, payload)
            offset = frameEnd
        }

        buffer = buffer.copyOfRange(offset, buffer.size)
        return results
    }

    companion object {
        private const val LENGTH_FIELD_SIZE = 4
        private val json = buildJson()

        // See ControlFrameCodec's buildJson() for why this builder call is
        // isolated in its own non-inline function.
        private fun buildJson(): Json = Json { ignoreUnknownKeys = true }

        // Table-driven dispatch keeps this file's cyclomatic complexity low:
        // one map lookup instead of a 14-branch `when` per message type.
        private val payloadDecoders: Map<Int, (JsonObject) -> ControlMessage> = mapOf(
            ControlMessage.TYPE_HELLO to { el -> json.decodeFromJsonElement(HelloDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_HELLO_ACK to { el -> json.decodeFromJsonElement(HelloAckDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_PAIR_CONFIRM to { el -> json.decodeFromJsonElement(PairConfirmDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_PAIR_RESULT to { el -> json.decodeFromJsonElement(PairResultDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_STREAM_START to { el -> json.decodeFromJsonElement(StreamStartDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_STREAM_STARTED to { el -> json.decodeFromJsonElement(StreamStartedDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_STREAM_STOP to { _ -> ControlMessage.StreamStop() },
            ControlMessage.TYPE_KEYFRAME_REQUEST to { _ -> ControlMessage.KeyframeRequest() },
            ControlMessage.TYPE_RECEIVER_REPORT to { el -> json.decodeFromJsonElement(ReceiverReportDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_STREAM_RECONFIGURE to { el -> json.decodeFromJsonElement(StreamReconfigureDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_PING to { el -> json.decodeFromJsonElement(PingDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_PONG to { el -> json.decodeFromJsonElement(PongDto.serializer(), el).toMessage() },
            ControlMessage.TYPE_BYE to { el -> json.decodeFromJsonElement(ByeDto.serializer(), el).toMessage() },
        )

        private fun decodeMessage(typeCode: Int, payloadBytes: ByteArray): ControlDecodeResult {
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
}
