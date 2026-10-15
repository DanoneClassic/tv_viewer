package dev.tvcast.domain.support

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloIntent
import dev.tvcast.domain.Nonce
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingBackoff
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.domain.VideoConfig

/**
 * Drives a [ReceiverSession] the way the control connection would, with explicit
 * timestamps (no real clock) and deterministic randomness.
 *
 * It also plays the adapters: it keeps what is on screen (ShowPin/HidePin), what the
 * sender last learned on the wire (the HELLO_ACK nonce), what the media pipeline was
 * started with, and it applies StoreTrust to the trust store. Tests assert on those
 * observations and on the effects of the most recent event.
 */
class SessionHarness(
    pinDraw: Int = 4242,
    val trustStore: InMemoryTrustStore = InMemoryTrustStore(mapOf(KNOWN_SENDER to KNOWN_TOKEN)),
    identity: ReceiverIdentity = IDENTITY,
    /** The UDP port the (pretend) media receiver listens on once started. */
    private val mediaPort: Int = MEDIA_PORT,
    /**
     * Adapters that throw (or, for [Adapter.FOREGROUND], may not bring the app forward): the harness
     * then answers with the matching failure event.
     */
    var failing: Set<Adapter> = emptySet(),
) {
    enum class Adapter { MEDIA_START, MEDIA_STOP, TRUST_STORE, FOREGROUND }

    private val verifier = PairingVerifier(JcaHmacSha256())
    private val random = ScriptedRandomSource(pinDraw, firstByte = 0)
    val session = ReceiverSession(
        identity = identity,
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

    /** The receiver-wide pairing back-off, kept across sessions the way the control server keeps it. */
    var backoff: PairingBackoff = PairingBackoff()
        private set

    /**
     * Whether the TV app is shown (ADR-007), kept across sessions the way the control server keeps it.
     * A harness starts shown, as every receiver did before ADR-007.
     */
    var presence: ReceiverPresence = ReceiverPresence.SHOWN
        private set

    /** How often the session asked to bring the app to the foreground. */
    var broughtForward: Int = 0
        private set

    /** What the TV tells the user about the most recent event's chain (an error, say), or null. */
    var notice: ReceiverNotice? = null
        private set

    /** The PIN currently displayed on the TV, or null. */
    var pinOnScreen: String? = null
        private set

    /** The Mac named on the pairing screen ("Pair with …"), or null. */
    var pairingWith: String? = null
        private set

    /** Keepalive frames the receiver put on the wire, e.g. "PING 1000", "PONG 7". */
    val keepaliveSent = mutableListOf<String>()

    /** The nonce the sender received in the last HELLO_ACK. */
    var nonceOnWire: Nonce? = null
        private set

    /** The configuration the media pipeline is currently running with, or null. */
    var mediaRunningWith: StreamConfig? = null
        private set

    /** What became of each extra sender that knocked while a session was active, by name. */
    val clients = mutableMapOf<String, Client>()

    enum class Client { WAITING, BUSY, LET_IN, HUNG_UP }

    /** The extra sender whose connection is being reported right now ([knock]). */
    private var arriving: String? = null

    /** The extra sender the session asked to hold, until it is let in, turned away or dropped. */
    private var parked: String? = null

    /**
     * Feeds [event] and plays the adapters for its effects, in order. An adapter that answers
     * with an event of its own (the media port, say) ends the batch and that event is fed next,
     * as the Transition contract asks; [effects] then holds the effects of the whole chain.
     */
    fun on(event: SessionEvent, at: Long = now): SessionHarness {
        now = at
        val chain = mutableListOf<Effect>()
        var told: ReceiverNotice? = null
        var next: SessionEvent? = event
        while (next != null) {
            val transition = session.transition(state, next, at, backoff, presence)
            state = transition.state
            backoff = transition.backoff
            presence = transition.presence
            transition.notice?.let { told = it }
            next = performUntilAnswered(transition.effects, chain)
        }
        effects = chain
        notice = told
        return this
    }

    private fun performUntilAnswered(batch: List<Effect>, chain: MutableList<Effect>): SessionEvent? {
        for (effect in batch) {
            chain += effect
            perform(effect)?.let { return it }
        }
        return null
    }

    /** Plays the adapter for [effect]; returns the event the adapter answers with, if any. */
    private fun perform(effect: Effect): SessionEvent? {
        when (effect) {
            is Effect.StartMedia -> return startMedia(effect)
            Effect.StopMedia -> return stopMedia()
            is Effect.StoreTrust -> return storeTrust(effect)
            Effect.AdmitParkedClient -> return admitParked()
            Effect.BringToForeground -> return bringToForeground()
            else -> Unit
        }
        when (effect) {
            Effect.ParkSecondClient -> park()
            Effect.RejectSecondClient -> clients[checkNotNull(arriving)] = Client.BUSY
            Effect.RejectParkedClient -> releaseParked(Client.BUSY)
            Effect.DropParkedClient -> releaseParked(Client.HUNG_UP)
            else -> Unit
        }
        when (effect) {
            is Effect.ShowPin -> showPin(effect)
            Effect.HidePin -> hidePin()
            is Effect.SendPing -> keepaliveSent += "PING ${effect.t}"
            is Effect.SendPong -> keepaliveSent += "PONG ${effect.t}"
            is Effect.SendHelloAck -> nonceOnWire = effect.nonce
            else -> Unit
        }
        return null
    }

    private fun startMedia(effect: Effect.StartMedia): SessionEvent {
        if (Adapter.MEDIA_START in failing) return SessionEvent.MediaStartFailed
        mediaRunningWith = effect.config
        return SessionEvent.MediaStarted(mediaPort)
    }

    private fun bringToForeground(): SessionEvent? {
        broughtForward++
        return if (Adapter.FOREGROUND in failing) SessionEvent.ForegroundUnavailable else null
    }

    private fun stopMedia(): SessionEvent? {
        if (Adapter.MEDIA_STOP in failing) return SessionEvent.MediaStopFailed
        mediaRunningWith = null
        return null
    }

    private fun storeTrust(effect: Effect.StoreTrust): SessionEvent? {
        if (Adapter.TRUST_STORE in failing) return SessionEvent.TrustStoreFailed
        trustStore.put(effect.senderId, effect.pairingToken)
        return null
    }

    private fun park() {
        val name = checkNotNull(arriving) { "no sender is connecting" }
        parked = name
        clients[name] = Client.WAITING
    }

    private fun admitParked(): SessionEvent {
        releaseParked(Client.LET_IN)
        return SessionEvent.ParkedClientAdmitted
    }

    private fun releaseParked(outcome: Client) {
        clients[checkNotNull(parked) { "no sender is waiting" }] = outcome
        parked = null
    }

    private fun showPin(effect: Effect.ShowPin) {
        pinOnScreen = effect.pin
        pairingWith = effect.senderName
    }

    private fun hidePin() {
        pinOnScreen = null
        pairingWith = null
    }

    fun connect(at: Long = now) = on(SessionEvent.ClientConnected, at)

    fun hello(
        senderId: String,
        token: String?,
        version: Int = 1,
        name: String = "Test Mac",
        at: Long = now,
    ) = on(SessionEvent.HelloReceived(version, senderId, name, token), at)

    /** A HELLO that says why the sender connects (ADR-007). */
    fun helloWithIntent(senderId: String, token: String?, intent: HelloIntent, at: Long = now) =
        on(SessionEvent.HelloReceived(1, senderId, "Test Mac", token, intent), at)

    /** The TV app is shown (Android onStart) at [at]. */
    fun show(at: Long = now) = on(SessionEvent.ReceiverShown, at)

    /** The TV app is no longer shown (Home, another app) at [at]. */
    fun hide(at: Long = now) = on(SessionEvent.ReceiverHidden, at)

    fun helloKnown(at: Long = now) = hello(KNOWN_SENDER, KNOWN_TOKEN, at = at)

    fun helloUnknown(at: Long = now) = hello(NEW_SENDER, null, at = at)

    /** What a sender does after the user typed [pin]: proof over the nonce it got in HELLO_ACK. */
    fun confirmPin(pin: String, at: Long = now): SessionHarness {
        val nonce = checkNotNull(nonceOnWire) { "no nonce was sent" }
        return on(SessionEvent.PairConfirmReceived(verifier.proofFor(pin, nonce, NEW_SENDER)), at)
    }

    fun confirmCorrectPin(at: Long = now) = confirmPin(checkNotNull(pinOnScreen) { "no PIN on screen" }, at)

    fun confirmWrongPin(at: Long = now): SessionHarness {
        val right = checkNotNull(pinOnScreen) { "no PIN on screen" }
        return confirmPin(if (right == "0000") "0001" else "0000", at)
    }

    fun startStream(at: Long = now) = on(SessionEvent.StreamStartReceived(CONFIG), at)

    fun bye(reason: ByeReason = ByeReason.USER, at: Long = now) = on(SessionEvent.ByeReceived(reason), at)

    fun tick(at: Long) = on(SessionEvent.Tick, at)

    /** Another sender, [name], connects while this one's session is active. */
    fun knock(name: String, at: Long = now): SessionHarness {
        arriving = name
        return on(SessionEvent.SecondClientConnected, at).also { arriving = null }
    }

    fun stop(at: Long = now) = on(SessionEvent.ReceiverStopped, at)

    /** The waiting sender's first frame, read while it waits, is a HELLO from [senderId] (T8.8). */
    fun parkedHello(senderId: String, at: Long = now) = on(SessionEvent.ParkedHelloRead(senderId), at)

    /** Who the active session serves; a session still waiting for HELLO is taken to be [KNOWN_SENDER]'s. */
    fun activeSender(): String = when (val current = state) {
        is SessionState.ShowingPin -> current.senderId
        is SessionState.Connected -> current.senderId
        is SessionState.Streaming -> current.senderId
        else -> KNOWN_SENDER
    }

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
        "awaitingForeground" -> hide(at).connect(at).helloKnown(at)
        else -> error("unknown state name '$name'")
    }

    companion object {
        const val KNOWN_SENDER = "mac-device-A"
        const val KNOWN_TOKEN = "known-token-of-A"
        const val NEW_SENDER = "mac-device-new"
        const val MEDIA_PORT = 50_000

        /** What this test TV announces in every HELLO_ACK. */
        val IDENTITY = ReceiverIdentity(
            protocolVersion = 1,
            deviceId = "tv-living-room",
            deviceName = "Living Room TV",
            display = DisplayMode(width = 3840, height = 2160, refreshHz = 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )
        val CONFIG = StreamConfig(
            video = VideoConfig(codec = "h264", width = 1920, height = 1080, fps = 60, bitrate = 12_000_000),
            audio = AudioConfig(codec = "pcm", sampleRate = 48_000, channels = 2),
        )

        /** A STREAM_RECONFIGURE payload distinct from [CONFIG]'s video, to prove it is applied. */
        val RECONFIGURED_VIDEO = VideoConfig(codec = "h264", width = 1280, height = 720, fps = 30, bitrate = 6_000_000)

        fun nameOf(state: SessionState): String = when (state) {
            SessionState.Advertising -> "advertising"
            is SessionState.Handshaking -> "handshaking"
            is SessionState.ShowingPin -> "showingPin"
            is SessionState.Connected -> "connected"
            is SessionState.Streaming -> "streaming"
            is SessionState.AwaitingForeground -> "awaitingForeground"
        }
    }
}
