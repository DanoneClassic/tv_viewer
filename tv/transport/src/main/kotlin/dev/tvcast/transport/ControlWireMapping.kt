package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloStatus
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.ControlMessage

/** What this receiver announces about itself in every HELLO_ACK (docs/protocol.md §2.2). */
data class ReceiverProfile(
    val deviceId: String,
    val deviceName: String,
    val display: ControlMessage.Display,
    val videoCodecs: List<String>,
    val audioCodecs: List<String>,
)

/** docs/protocol.md §2.2: this receiver speaks wire protocol v1. */
private const val PROTOCOL_VERSION = 1

/**
 * Translates a decoded frame into what the session understands. Frames the session has no
 * event for (PONG, reports, …) still count as life signs for the heartbeat.
 */
fun ControlMessage.toSessionEvent(): SessionEvent = when (this) {
    is ControlMessage.Hello -> SessionEvent.HelloReceived(protocolVersion, deviceId, deviceName, pairingToken)
    is ControlMessage.PairConfirm -> SessionEvent.PairConfirmReceived(proof)
    is ControlMessage.StreamStart -> SessionEvent.StreamStartReceived(StreamConfig(video.toDomain(), audio?.toDomain()))
    is ControlMessage.StreamStop -> SessionEvent.StreamStopReceived
    is ControlMessage.Ping -> SessionEvent.PingReceived(t)
    is ControlMessage.Bye -> SessionEvent.ByeReceived(byeReasonOf(reason))
    else -> SessionEvent.FrameReceived
}

/** The wire message a session effect sends to the sender, or null when the effect is handled locally. */
fun Effect.toWireMessage(profile: ReceiverProfile): ControlMessage? = when (this) {
    is Effect.SendHelloAck -> profile.helloAck(status, nonce?.base64)
    is Effect.SendPairResult -> ControlMessage.PairResult(ok, pairingToken, attemptsLeft)
    is Effect.SendBye -> ControlMessage.Bye(reason.wire())
    Effect.RejectSecondClient -> ControlMessage.Bye(ByeReason.BUSY.wire())
    is Effect.SendPing -> ControlMessage.Ping(t)
    is Effect.SendPong -> ControlMessage.Pong(t)
    else -> null
}

private fun ReceiverProfile.helloAck(status: HelloStatus, nonce: String?) = ControlMessage.HelloAck(
    protocolVersion = PROTOCOL_VERSION,
    deviceId = deviceId,
    deviceName = deviceName,
    status = status.name.lowercase(),
    nonce = nonce,
    display = display,
    videoCodecs = videoCodecs,
    audioCodecs = audioCodecs,
)

/** The enum names are the wire strings upper-cased (docs/protocol.md §2.2 BYE reasons). */
private fun ByeReason.wire(): String = name.lowercase()

/** Any BYE ends the session; a reason we do not know is treated as the peer's protocol error. */
private fun byeReasonOf(wire: String): ByeReason =
    ByeReason.entries.firstOrNull { it.wire() == wire } ?: ByeReason.PROTOCOL_ERROR

private fun ControlMessage.VideoConfig.toDomain() = VideoConfig(codec, width, height, fps, bitrate)

private fun ControlMessage.AudioConfig.toDomain() = AudioConfig(codec, sampleRate, channels)
