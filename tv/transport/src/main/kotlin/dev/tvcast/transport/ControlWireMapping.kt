package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloIntent
import dev.tvcast.domain.HelloStatus
import dev.tvcast.domain.Nonce
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport

/** A frame as the decoder delivered it: a message, or the sender's protocol error (docs/protocol.md §2.1). */
fun ControlDecodeResult.toSessionEvent(): SessionEvent = when (this) {
    is ControlDecodeResult.Ok -> message.toSessionEvent()
    is ControlDecodeResult.Error -> SessionEvent.ProtocolErrorReceived
}

/**
 * Translates a decoded frame into what the session understands. Frames the session has no
 * event for (reports, …) still count as life signs for the heartbeat.
 */
fun ControlMessage.toSessionEvent(): SessionEvent = when (this) {
    is ControlMessage.Hello -> SessionEvent.HelloReceived(protocolVersion, deviceId, deviceName, pairingToken, helloIntentOf(intent))
    is ControlMessage.PairConfirm -> SessionEvent.PairConfirmReceived(proof)
    is ControlMessage.StreamStart -> SessionEvent.StreamStartReceived(StreamConfig(video.toDomain(), audio?.toDomain()))
    is ControlMessage.StreamStop -> SessionEvent.StreamStopReceived
    is ControlMessage.StreamReconfigure ->
        SessionEvent.StreamReconfigureReceived(VideoConfig(codec, width, height, fps, bitrate))
    is ControlMessage.Ping -> SessionEvent.PingReceived(t)
    is ControlMessage.Pong -> SessionEvent.PongReceived(t)
    is ControlMessage.Bye -> SessionEvent.ByeReceived(byeReasonOf(reason))
    is ControlMessage.Unknown -> SessionEvent.UnknownMessageReceived
    else -> SessionEvent.FrameReceived
}

/** The wire message a session effect sends to the sender, or null when the effect is handled locally. */
fun Effect.toWireMessage(): ControlMessage? = when (this) {
    is Effect.SendHelloAck -> identity.helloAck(status, nonce)
    is Effect.SendPairResult -> ControlMessage.PairResult(ok, pairingToken, attemptsLeft)
    is Effect.SendStreamStarted -> ControlMessage.StreamStarted(mediaPort)
    is Effect.SendBye -> ControlMessage.Bye(reason.wire())
    Effect.RejectSecondClient, Effect.RejectParkedClient -> ControlMessage.Bye(ByeReason.BUSY.wire())
    is Effect.SendPing -> ControlMessage.Ping(t)
    is Effect.SendPong -> ControlMessage.Pong(t)
    Effect.SendKeyframeRequest -> ControlMessage.KeyframeRequest()
    else -> null
}

/**
 * The RECEIVER_REPORT for the video counts since the previous report (docs/protocol.md §4.8), with
 * the period's [measurements]; without any, `jitterMs` and `decodeMs` are 0 ("not measured").
 */
fun VideoReport.toWireMessage(measurements: VideoMeasurements? = null): ControlMessage.ReceiverReport =
    ControlMessage.ReceiverReport(
        received = received.toWireInt(),
        lost = lost.toWireInt(),
        lateFrames = lateFrames.toWireInt(),
        jitterMs = (measurements?.jitterMs ?: 0).toWireInt(),
        decodeMs = (measurements?.decodeMs ?: 0).toWireInt(),
    )

/** A count past the wire's int range saturates instead of wrapping to a negative number. */
private fun Long.toWireInt(): Int = coerceAtMost(Int.MAX_VALUE.toLong()).toInt()

private fun ReceiverIdentity.helloAck(status: HelloStatus, nonce: Nonce?) = ControlMessage.HelloAck(
    protocolVersion = protocolVersion,
    deviceId = deviceId,
    deviceName = deviceName,
    status = status.name.lowercase(),
    nonce = nonce?.base64,
    display = display.toWire(),
    videoCodecs = videoCodecs,
    audioCodecs = audioCodecs,
)

private fun DisplayMode.toWire() = ControlMessage.Display(width, height, refreshHz)

/** The enum names are the wire strings upper-cased (docs/protocol.md §2.2 BYE reasons). */
private fun ByeReason.wire(): String = name.lowercase()

/** Any BYE ends the session; a reason we do not know is treated as the peer's protocol error. */
private fun byeReasonOf(wire: String): ByeReason =
    ByeReason.entries.firstOrNull { it.wire() == wire } ?: ByeReason.PROTOCOL_ERROR

private fun ControlMessage.VideoConfig.toDomain() = VideoConfig(codec, width, height, fps, bitrate)

private fun ControlMessage.AudioConfig.toDomain() = AudioConfig(codec, sampleRate, channels)

/**
 * ADR-007, docs/protocol.md §2.2: only an explicit "reconnect" is an automatic retry. A missing intent
 * (an older sender) is "user", and so is a value this receiver does not know yet: a sender's later
 * reason to connect is still the person asking for this TV more often than not.
 */
private fun helloIntentOf(intent: String?): HelloIntent =
    if (intent == RECONNECT_INTENT) HelloIntent.RECONNECT else HelloIntent.USER

private const val RECONNECT_INTENT = "reconnect"
