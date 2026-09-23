package dev.tvcast.domain.support

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.domain.VideoConfig

/**
 * Drives a [ReceiverSession] the way the control connection would, with explicit
 * timestamps (no real clock) and deterministic randomness. Holds only the current
 * state and the effects of the most recent event, i.e. what an observer of the TV
 * and of the wire would see.
 */
class SessionHarness(
    pinDraw: Int = 4242,
    val trustStore: InMemoryTrustStore = InMemoryTrustStore(mapOf(KNOWN_SENDER to KNOWN_TOKEN)),
) {
    private val verifier = PairingVerifier(JcaHmacSha256())
    private val random = ScriptedRandomSource(pinDraw, firstByte = 0)
    val session = ReceiverSession(
        trustStore = trustStore,
        pins = PinGenerator(random),
        nonces = NonceGenerator(random),
        tokens = TokenGenerator(random),
        verifier = verifier,
    )

    var state: SessionState = SessionState.Advertising
        private set
    var effects: List<Effect> = emptyList()
        private set
    var now: Long = 0
        private set

    fun on(event: SessionEvent, at: Long = now): SessionHarness {
        now = at
        val transition = session.transition(state, event, at)
        state = transition.state
        effects = transition.effects
        return this
    }

    fun connect(at: Long = now) = on(SessionEvent.ClientConnected, at)

    fun hello(
        senderId: String,
        token: String?,
        version: Int = 1,
        at: Long = now,
    ) = on(SessionEvent.HelloReceived(version, senderId, "Test Mac", token), at)

    fun helloKnown(at: Long = now) = hello(KNOWN_SENDER, KNOWN_TOKEN, at = at)

    fun helloUnknown(at: Long = now) = hello(NEW_SENDER, null, at = at)

    fun confirmPin(pin: String, at: Long = now): SessionHarness {
        val showing = state as SessionState.ShowingPin
        return on(SessionEvent.PairConfirmReceived(verifier.proofFor(pin, showing.nonce, NEW_SENDER)), at)
    }

    fun confirmCorrectPin(at: Long = now) = confirmPin((state as SessionState.ShowingPin).pin, at)

    fun confirmWrongPin(at: Long = now): SessionHarness {
        val right = (state as SessionState.ShowingPin).pin
        return confirmPin(if (right == "0000") "0001" else "0000", at)
    }

    fun startStream(at: Long = now) = on(SessionEvent.StreamStartReceived(CONFIG), at)

    fun bye(reason: ByeReason = ByeReason.USER, at: Long = now) = on(SessionEvent.ByeReceived(reason), at)

    fun tick(at: Long) = on(SessionEvent.Tick, at)

    // ---- reach a named state through real protocol steps ----

    fun toHandshaking(at: Long = 0) = connect(at)

    fun toShowingPin(at: Long = 0) = connect(at).helloUnknown(at)

    fun toConnected(at: Long = 0) = connect(at).helloKnown(at)

    fun toStreaming(at: Long = 0) = toConnected(at).startStream(at)

    fun toState(name: String, at: Long = 0): SessionHarness = when (name) {
        "advertising" -> this
        "handshaking" -> toHandshaking(at)
        "showingPin" -> toShowingPin(at)
        "connected" -> toConnected(at)
        "streaming" -> toStreaming(at)
        else -> error("unknown state name '$name'")
    }

    companion object {
        const val KNOWN_SENDER = "mac-device-A"
        const val KNOWN_TOKEN = "known-token-of-A"
        const val NEW_SENDER = "mac-device-new"
        val CONFIG = StreamConfig(
            video = VideoConfig(codec = "h264", width = 1920, height = 1080, fps = 60, bitrate = 12_000_000),
            audio = AudioConfig(codec = "pcm", sampleRate = 48_000, channels = 2),
        )

        fun nameOf(state: SessionState): String = when (state) {
            SessionState.Advertising -> "advertising"
            is SessionState.Handshaking -> "handshaking"
            is SessionState.ShowingPin -> "showingPin"
            is SessionState.Connected -> "connected"
            is SessionState.Streaming -> "streaming"
        }
    }
}
