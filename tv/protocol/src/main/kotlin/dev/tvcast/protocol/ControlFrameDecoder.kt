package dev.tvcast.protocol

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

        // Table-driven dispatch keeps this file's cyclomatic complexity low:
        // one map lookup instead of a 13-branch `when` per message type.
        private val payloadDecoders: Map<Int, (JsonValue.Obj) -> ControlMessage> = mapOf(
            ControlMessage.TYPE_HELLO to ::decodeHello,
            ControlMessage.TYPE_HELLO_ACK to ::decodeHelloAck,
            ControlMessage.TYPE_PAIR_CONFIRM to { o -> ControlMessage.PairConfirm(proof = o.requireString("proof")) },
            ControlMessage.TYPE_PAIR_RESULT to ::decodePairResult,
            ControlMessage.TYPE_STREAM_START to ::decodeStreamStart,
            ControlMessage.TYPE_STREAM_STARTED to { o -> ControlMessage.StreamStarted(mediaPort = o.requireInt("mediaPort")) },
            ControlMessage.TYPE_STREAM_STOP to { _ -> ControlMessage.StreamStop() },
            ControlMessage.TYPE_KEYFRAME_REQUEST to { _ -> ControlMessage.KeyframeRequest() },
            ControlMessage.TYPE_RECEIVER_REPORT to ::decodeReceiverReport,
            ControlMessage.TYPE_STREAM_RECONFIGURE to ::decodeStreamReconfigure,
            ControlMessage.TYPE_PING to { o -> ControlMessage.Ping(t = o.requireLong("t")) },
            ControlMessage.TYPE_PONG to { o -> ControlMessage.Pong(t = o.requireLong("t")) },
            ControlMessage.TYPE_BYE to { o -> ControlMessage.Bye(reason = o.requireString("reason")) },
        )

        private fun decodeHello(o: JsonValue.Obj) = ControlMessage.Hello(
            protocolVersion = o.requireInt("protocolVersion"),
            deviceId = o.requireString("deviceId"),
            deviceName = o.requireString("deviceName"),
            pairingToken = o.optionalString("pairingToken"),
        )

        private fun decodeDisplay(o: JsonValue.Obj) = ControlMessage.Display(
            width = o.requireInt("width"),
            height = o.requireInt("height"),
            refreshHz = o.requireInt("refreshHz"),
        )

        private fun decodeHelloAck(o: JsonValue.Obj) = ControlMessage.HelloAck(
            protocolVersion = o.requireInt("protocolVersion"),
            deviceId = o.requireString("deviceId"),
            deviceName = o.requireString("deviceName"),
            status = o.requireString("status"),
            nonce = o.optionalString("nonce"),
            display = decodeDisplay(o.requireObject("display")),
            videoCodecs = o.requireStringArray("videoCodecs"),
            audioCodecs = o.requireStringArray("audioCodecs"),
        )

        private fun decodePairResult(o: JsonValue.Obj) = ControlMessage.PairResult(
            ok = o.requireBoolean("ok"),
            pairingToken = o.optionalString("pairingToken"),
            attemptsLeft = o.requireInt("attemptsLeft"),
        )

        private fun decodeVideoConfig(o: JsonValue.Obj) = ControlMessage.VideoConfig(
            codec = o.requireString("codec"),
            width = o.requireInt("width"),
            height = o.requireInt("height"),
            fps = o.requireInt("fps"),
            bitrate = o.requireInt("bitrate"),
        )

        private fun decodeAudioConfig(o: JsonValue.Obj) = ControlMessage.AudioConfig(
            codec = o.requireString("codec"),
            sampleRate = o.requireInt("sampleRate"),
            channels = o.requireInt("channels"),
        )

        private fun decodeStreamStart(o: JsonValue.Obj) = ControlMessage.StreamStart(
            video = decodeVideoConfig(o.requireObject("video")),
            audio = o.optionalObject("audio")?.let { decodeAudioConfig(it) },
        )

        private fun decodeReceiverReport(o: JsonValue.Obj) = ControlMessage.ReceiverReport(
            received = o.requireInt("received"),
            lost = o.requireInt("lost"),
            lateFrames = o.requireInt("lateFrames"),
            jitterMs = o.requireInt("jitterMs"),
            decodeMs = o.requireInt("decodeMs"),
        )

        private fun decodeStreamReconfigure(o: JsonValue.Obj) = ControlMessage.StreamReconfigure(
            codec = o.requireString("codec"),
            width = o.requireInt("width"),
            height = o.requireInt("height"),
            fps = o.requireInt("fps"),
            bitrate = o.requireInt("bitrate"),
        )

        private fun decodeMessage(typeCode: Int, payloadBytes: ByteArray): ControlDecodeResult {
            val element = try {
                JsonParser.parse(payloadBytes.toString(Charsets.UTF_8))
            } catch (e: JsonParseException) {
                return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
            }
            if (element !is JsonValue.Obj) return ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)

            val decode = payloadDecoders[typeCode]
                ?: return ControlDecodeResult.Ok(ControlMessage.Unknown(typeCode, element))

            return try {
                ControlDecodeResult.Ok(decode(element))
            } catch (e: JsonFieldException) {
                ControlDecodeResult.Error(ControlDecodeError.BAD_PAYLOAD)
            }
        }
    }
}
