package dev.tvcast.protocol

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable

/**
 * JSON wire shapes for the control channel payloads (docs/protocol.md
 * §2.2). Kept separate from [ControlMessage] because kotlinx-serialization
 * requires a `@Serializable` class's superclass to itself be serializable
 * with a no-arg constructor; [ControlMessage] carries `typeCode` instead, so
 * these DTOs exist purely to talk to the JSON layer and are converted
 * to/from [ControlMessage] in ControlFrameCodec/ControlFrameDecoder.
 */

@OptIn(ExperimentalSerializationApi::class)
@Serializable
internal class HelloDto(
    val protocolVersion: Int,
    val deviceId: String,
    val deviceName: String,
    val pairingToken: String? = null,
    // ADR-007: optional, so it is left out rather than sent as null when there is none (older senders send none).
    @EncodeDefault(EncodeDefault.Mode.NEVER) val intent: String? = null,
) {
    fun toMessage() = ControlMessage.Hello(protocolVersion, deviceId, deviceName, pairingToken, intent)

    companion object {
        fun from(m: ControlMessage.Hello) = HelloDto(m.protocolVersion, m.deviceId, m.deviceName, m.pairingToken, m.intent)
    }
}

@Serializable
internal class DisplayDto(val width: Int, val height: Int, val refreshHz: Int) {
    fun toMessage() = ControlMessage.Display(width, height, refreshHz)

    companion object {
        fun from(d: ControlMessage.Display) = DisplayDto(d.width, d.height, d.refreshHz)
    }
}

@Serializable
internal class HelloAckDto(
    val protocolVersion: Int,
    val deviceId: String,
    val deviceName: String,
    val status: String,
    val nonce: String? = null,
    val display: DisplayDto,
    val videoCodecs: List<String>,
    val audioCodecs: List<String>,
) {
    fun toMessage() = ControlMessage.HelloAck(
        protocolVersion, deviceId, deviceName, status, nonce, display.toMessage(), videoCodecs, audioCodecs,
    )

    companion object {
        fun from(m: ControlMessage.HelloAck) = HelloAckDto(
            m.protocolVersion, m.deviceId, m.deviceName, m.status, m.nonce,
            DisplayDto.from(m.display), m.videoCodecs, m.audioCodecs,
        )
    }
}

@Serializable
internal class PairConfirmDto(val proof: String) {
    fun toMessage() = ControlMessage.PairConfirm(proof)

    companion object {
        fun from(m: ControlMessage.PairConfirm) = PairConfirmDto(m.proof)
    }
}

@Serializable
internal class PairResultDto(val ok: Boolean, val pairingToken: String? = null, val attemptsLeft: Int) {
    fun toMessage() = ControlMessage.PairResult(ok, pairingToken, attemptsLeft)

    companion object {
        fun from(m: ControlMessage.PairResult) = PairResultDto(m.ok, m.pairingToken, m.attemptsLeft)
    }
}

@Serializable
internal class VideoConfigDto(val codec: String, val width: Int, val height: Int, val fps: Int, val bitrate: Int) {
    fun toMessage() = ControlMessage.VideoConfig(codec, width, height, fps, bitrate)

    companion object {
        fun from(c: ControlMessage.VideoConfig) = VideoConfigDto(c.codec, c.width, c.height, c.fps, c.bitrate)
    }
}

@Serializable
internal class AudioConfigDto(val codec: String, val sampleRate: Int, val channels: Int) {
    fun toMessage() = ControlMessage.AudioConfig(codec, sampleRate, channels)

    companion object {
        fun from(c: ControlMessage.AudioConfig) = AudioConfigDto(c.codec, c.sampleRate, c.channels)
    }
}

@Serializable
internal class StreamStartDto(val video: VideoConfigDto, val audio: AudioConfigDto?) {
    fun toMessage() = ControlMessage.StreamStart(video.toMessage(), audio?.toMessage())

    companion object {
        fun from(m: ControlMessage.StreamStart) =
            StreamStartDto(VideoConfigDto.from(m.video), m.audio?.let { AudioConfigDto.from(it) })
    }
}

@Serializable
internal class StreamStartedDto(val mediaPort: Int) {
    fun toMessage() = ControlMessage.StreamStarted(mediaPort)

    companion object {
        fun from(m: ControlMessage.StreamStarted) = StreamStartedDto(m.mediaPort)
    }
}

@Serializable
internal class ReceiverReportDto(
    val received: Int,
    val lost: Int,
    val lateFrames: Int,
    val jitterMs: Int,
    val decodeMs: Int,
) {
    fun toMessage() = ControlMessage.ReceiverReport(received, lost, lateFrames, jitterMs, decodeMs)

    companion object {
        fun from(m: ControlMessage.ReceiverReport) =
            ReceiverReportDto(m.received, m.lost, m.lateFrames, m.jitterMs, m.decodeMs)
    }
}

@Serializable
internal class StreamReconfigureDto(val codec: String, val width: Int, val height: Int, val fps: Int, val bitrate: Int) {
    fun toMessage() = ControlMessage.StreamReconfigure(codec, width, height, fps, bitrate)

    companion object {
        fun from(m: ControlMessage.StreamReconfigure) =
            StreamReconfigureDto(m.codec, m.width, m.height, m.fps, m.bitrate)
    }
}

@Serializable
internal class PingDto(val t: Long) {
    fun toMessage() = ControlMessage.Ping(t)

    companion object {
        fun from(m: ControlMessage.Ping) = PingDto(m.t)
    }
}

@Serializable
internal class PongDto(val t: Long) {
    fun toMessage() = ControlMessage.Pong(t)

    companion object {
        fun from(m: ControlMessage.Pong) = PongDto(m.t)
    }
}

@Serializable
internal class ByeDto(val reason: String) {
    fun toMessage() = ControlMessage.Bye(reason)

    companion object {
        fun from(m: ControlMessage.Bye) = ByeDto(m.reason)
    }
}
