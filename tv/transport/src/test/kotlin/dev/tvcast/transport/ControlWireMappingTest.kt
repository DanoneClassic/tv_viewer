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
import dev.tvcast.protocol.ControlDecodeError
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.protocol.PROTOCOL_VERSION
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.support.ServerFixture
import kotlinx.serialization.json.JsonObject
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Named
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.EnumSource
import org.junit.jupiter.params.provider.MethodSource

/** The transport only translates between wire messages (docs/protocol.md §2.2) and the session's events/effects. */
class ControlWireMappingTest {

    @ParameterizedTest(name = "{0}")
    @MethodSource("messagesToEvents")
    fun `a received control message becomes the matching session event`(message: ControlMessage, event: SessionEvent) {
        assertThat(message.toSessionEvent()).isEqualTo(event)
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("effectsToMessages")
    fun `a session effect that talks to the sender becomes the matching wire message`(
        effect: Effect,
        message: ControlMessage?,
    ) {
        assertThat(effect.toWireMessage()).isEqualTo(message)
    }

    @ParameterizedTest(name = "{0}")
    @EnumSource(ControlDecodeError::class)
    fun `a frame that failed to decode is the sender's protocol error`(error: ControlDecodeError) {
        assertThat(ControlDecodeResult.Error(error).toSessionEvent()).isEqualTo(SessionEvent.ProtocolErrorReceived)
    }

    @Test
    fun `a frame that decoded becomes the event for its message`() {
        assertThat(ControlDecodeResult.Ok(ControlMessage.Ping(7)).toSessionEvent()).isEqualTo(SessionEvent.PingReceived(7))
    }

    @Test
    fun `HELLO_ACK announces exactly the identity the session chose`() {
        val identity = ReceiverIdentity(
            protocolVersion = 7,
            deviceId = "tv-2",
            deviceName = "Кухня",
            display = DisplayMode(3840, 2160, 120),
            videoCodecs = listOf("h264", "hevc"),
            audioCodecs = listOf("pcm", "opus"),
        )

        val ack = Effect.SendHelloAck(HelloStatus.OK, identity).toWireMessage() as ControlMessage.HelloAck

        assertThat(ack).isEqualTo(
            ControlMessage.HelloAck(
                protocolVersion = 7,
                deviceId = "tv-2",
                deviceName = "Кухня",
                status = "ok",
                nonce = null,
                display = ControlMessage.Display(3840, 2160, 120),
                videoCodecs = listOf("h264", "hevc"),
                audioCodecs = listOf("pcm", "opus"),
            ),
        )
    }

    @Test
    fun `a video report becomes RECEIVER_REPORT with jitter and decode time not measured yet`() {
        assertThat(VideoReport(received = 120, lost = 3, lateFrames = 2).toWireMessage())
            .isEqualTo(ControlMessage.ReceiverReport(received = 120, lost = 3, lateFrames = 2, jitterMs = 0, decodeMs = 0))
    }

    @Test
    fun `the measured jitter and decode time go into RECEIVER_REPORT`() {
        val measured = VideoMeasurements(jitterMs = 7, decodeMs = 4, renderedFrames = 60, bytes = 1_000, windowMs = 1_000)

        assertThat(VideoReport(received = 120, lost = 3, lateFrames = 2).toWireMessage(measured))
            .isEqualTo(ControlMessage.ReceiverReport(received = 120, lost = 3, lateFrames = 2, jitterMs = 7, decodeMs = 4))
    }

    @Test
    fun `measurements beyond the wire's int range are clamped too`() {
        val huge = Int.MAX_VALUE.toLong() + 1
        val measured = VideoMeasurements(jitterMs = huge, decodeMs = huge, renderedFrames = 0, bytes = 0, windowMs = 0)

        assertThat(VideoReport(0, 0, 0).toWireMessage(measured))
            .isEqualTo(ControlMessage.ReceiverReport(0, 0, 0, Int.MAX_VALUE, Int.MAX_VALUE))
    }

    @Test
    fun `counts beyond the wire's int range are clamped, not wrapped`() {
        val huge = Int.MAX_VALUE.toLong() + 1

        assertThat(VideoReport(received = huge, lost = huge, lateFrames = huge).toWireMessage())
            .isEqualTo(ControlMessage.ReceiverReport(Int.MAX_VALUE, Int.MAX_VALUE, Int.MAX_VALUE, 0, 0))
    }

    companion object {
        private val IDENTITY = ServerFixture.IDENTITY

        private fun ack(status: String, nonce: String? = null) = ControlMessage.HelloAck(
            protocolVersion = PROTOCOL_VERSION,
            deviceId = "tv-1",
            deviceName = "Living Room",
            status = status,
            nonce = nonce,
            display = ControlMessage.Display(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )

        private fun case(name: String, a: Any?, b: Any?): Arguments = Arguments.of(Named.of(name, a), b)

        private val video = ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000)

        @JvmStatic
        fun messagesToEvents(): List<Arguments> = listOf(
            case(
                "HELLO with token",
                ControlMessage.Hello(1, "mac-1", "MacBook", "tok"),
                SessionEvent.HelloReceived(1, "mac-1", "MacBook", "tok"),
            ),
            case(
                "HELLO without token",
                ControlMessage.Hello(2, "mac-2", "iMac", null),
                SessionEvent.HelloReceived(2, "mac-2", "iMac", null),
            ),
            // ADR-007, docs/protocol.md §2.2: a missing intent (above) is "user", like an unknown one.
            case(
                "HELLO intent user",
                ControlMessage.Hello(1, "mac-1", "MacBook", "tok", intent = "user"),
                SessionEvent.HelloReceived(1, "mac-1", "MacBook", "tok", HelloIntent.USER),
            ),
            case(
                "HELLO intent reconnect",
                ControlMessage.Hello(1, "mac-1", "MacBook", "tok", intent = "reconnect"),
                SessionEvent.HelloReceived(1, "mac-1", "MacBook", "tok", HelloIntent.RECONNECT),
            ),
            case(
                "HELLO with an intent this receiver does not know counts as user",
                ControlMessage.Hello(1, "mac-1", "MacBook", "tok", intent = "wake"),
                SessionEvent.HelloReceived(1, "mac-1", "MacBook", "tok", HelloIntent.USER),
            ),
            case("PAIR_CONFIRM", ControlMessage.PairConfirm("cHJvb2Y="), SessionEvent.PairConfirmReceived("cHJvb2Y=")),
            case(
                "STREAM_START with audio",
                ControlMessage.StreamStart(video, ControlMessage.AudioConfig("pcm", 48_000, 2)),
                SessionEvent.StreamStartReceived(
                    StreamConfig(VideoConfig("h264", 1920, 1080, 60, 12_000_000), AudioConfig("pcm", 48_000, 2)),
                ),
            ),
            case(
                "STREAM_START without audio",
                ControlMessage.StreamStart(ControlMessage.VideoConfig("h264", 1280, 720, 30, 4_000_000), null),
                SessionEvent.StreamStartReceived(StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), null)),
            ),
            case("STREAM_STOP", ControlMessage.StreamStop(), SessionEvent.StreamStopReceived),
            case("PING", ControlMessage.Ping(4_000), SessionEvent.PingReceived(4_000)),
            case("BYE user", ControlMessage.Bye("user"), SessionEvent.ByeReceived(ByeReason.USER)),
            case("BYE protocol_error", ControlMessage.Bye("protocol_error"), SessionEvent.ByeReceived(ByeReason.PROTOCOL_ERROR)),
            case("BYE timeout", ControlMessage.Bye("timeout"), SessionEvent.ByeReceived(ByeReason.TIMEOUT)),
            case(
                "BYE version_mismatch",
                ControlMessage.Bye("version_mismatch"),
                SessionEvent.ByeReceived(ByeReason.VERSION_MISMATCH),
            ),
            case(
                "BYE pairing_failed",
                ControlMessage.Bye("pairing_failed"),
                SessionEvent.ByeReceived(ByeReason.PAIRING_FAILED),
            ),
            case("BYE busy", ControlMessage.Bye("busy"), SessionEvent.ByeReceived(ByeReason.BUSY)),
            case(
                "BYE with an unknown reason still ends the session",
                ControlMessage.Bye("gone fishing"),
                SessionEvent.ByeReceived(ByeReason.PROTOCOL_ERROR),
            ),
            case("PONG is a round trip sample", ControlMessage.Pong(1), SessionEvent.PongReceived(1)),
            case("KEYFRAME_REQUEST", ControlMessage.KeyframeRequest(), SessionEvent.FrameReceived),
            case("RECEIVER_REPORT", ControlMessage.ReceiverReport(1, 0, 0, 2, 3), SessionEvent.FrameReceived),
            case(
                "STREAM_RECONFIGURE",
                ControlMessage.StreamReconfigure("h264", 1280, 720, 30, 4_000_000),
                SessionEvent.StreamReconfigureReceived(VideoConfig("h264", 1280, 720, 30, 4_000_000)),
            ),
            case("STREAM_STARTED", ControlMessage.StreamStarted(5_000), SessionEvent.FrameReceived),
            case("HELLO_ACK", ack("ok"), SessionEvent.FrameReceived),
            case("PAIR_RESULT", ControlMessage.PairResult(true, "t", 3), SessionEvent.FrameReceived),
            case(
                "unknown type",
                ControlMessage.Unknown(0x55, JsonObject(emptyMap())),
                SessionEvent.UnknownMessageReceived,
            ),
        )

        @JvmStatic
        fun effectsToMessages(): List<Arguments> = listOf(
            case("HELLO_ACK ok", Effect.SendHelloAck(HelloStatus.OK, IDENTITY), ack("ok")),
            case(
                "HELLO_ACK pairing_required with nonce",
                Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, IDENTITY, Nonce("AAECAwQFBgcICQoLDA0ODw==")),
                ack("pairing_required", "AAECAwQFBgcICQoLDA0ODw=="),
            ),
            case(
                "HELLO_ACK version_mismatch",
                Effect.SendHelloAck(HelloStatus.VERSION_MISMATCH, IDENTITY),
                ack("version_mismatch"),
            ),
            case(
                "PAIR_RESULT ok",
                Effect.SendPairResult(ok = true, pairingToken = "dG9rZW4=", attemptsLeft = 3),
                ControlMessage.PairResult(ok = true, pairingToken = "dG9rZW4=", attemptsLeft = 3),
            ),
            case(
                "PAIR_RESULT wrong PIN",
                Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = 2),
                ControlMessage.PairResult(ok = false, pairingToken = null, attemptsLeft = 2),
            ),
            case("BYE user", Effect.SendBye(ByeReason.USER), ControlMessage.Bye("user")),
            case("BYE protocol_error", Effect.SendBye(ByeReason.PROTOCOL_ERROR), ControlMessage.Bye("protocol_error")),
            case("BYE timeout", Effect.SendBye(ByeReason.TIMEOUT), ControlMessage.Bye("timeout")),
            case(
                "BYE version_mismatch",
                Effect.SendBye(ByeReason.VERSION_MISMATCH),
                ControlMessage.Bye("version_mismatch"),
            ),
            case("BYE pairing_failed", Effect.SendBye(ByeReason.PAIRING_FAILED), ControlMessage.Bye("pairing_failed")),
            case("BYE busy", Effect.SendBye(ByeReason.BUSY), ControlMessage.Bye("busy")),
            case("second client gets BYE busy", Effect.RejectSecondClient, ControlMessage.Bye("busy")),
            case("parked client gets BYE busy", Effect.RejectParkedClient, ControlMessage.Bye("busy")),
            case("parking a client says nothing", Effect.ParkSecondClient, null),
            case("letting a parked client in says nothing", Effect.AdmitParkedClient, null),
            case("dropping a parked client says nothing", Effect.DropParkedClient, null),
            case("STREAM_STARTED", Effect.SendStreamStarted(mediaPort = 51_234), ControlMessage.StreamStarted(51_234)),
            case("PING", Effect.SendPing(t = 1_000), ControlMessage.Ping(1_000)),
            case("KEYFRAME_REQUEST", Effect.SendKeyframeRequest, ControlMessage.KeyframeRequest()),
            case("RECEIVER_REPORT is built from the media counts, not from the effect", Effect.SendReceiverReport, null),
            case("PONG", Effect.SendPong(t = 12_345), ControlMessage.Pong(12_345)),
            case("show PIN is local", Effect.ShowPin("0420", "MacBook"), null),
            case("hide PIN is local", Effect.HidePin, null),
            case("store trust is local", Effect.StoreTrust("mac-1", "tok"), null),
            case(
                "start media is answered by the media adapter",
                Effect.StartMedia(StreamConfig(VideoConfig("h264", 1, 1, 1, 1), null)),
                null,
            ),
            case("stop media is local", Effect.StopMedia, null),
            case("close is not a message", Effect.CloseConnection, null),
        )
    }
}
