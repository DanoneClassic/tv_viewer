package dev.tvcast.domain

/** HELLO_ACK status values (docs/protocol.md §2.2). */
enum class HelloStatus { OK, PAIRING_REQUIRED, VERSION_MISMATCH }

/** BYE reasons (docs/protocol.md §2.2). */
enum class ByeReason { USER, PROTOCOL_ERROR, TIMEOUT, VERSION_MISMATCH, PAIRING_FAILED, BUSY }

/**
 * Receiver session states (docs/architecture.md "ReceiverSession (TV)").
 * Timestamps are monotonic milliseconds supplied by the caller.
 */
sealed class SessionState(
    /** Effects that undo what this state started (screen, media) when the session ends. */
    val teardown: List<Effect> = emptyList(),
) {
    /** This state after a frame from the peer arrived at [now]; only live sessions track it. */
    open fun heardFromPeer(now: Long): SessionState = this

    /**
     * When a second sender connected and was parked to wait for this session to end (the reconnect
     * grace, [ReceiverSession.RECONNECT_GRACE_MILLIS]), or null when nobody waits. Only an active
     * session can have one.
     */
    open val parkedSince: Long? get() = null

    /** This state with [parkedSince] replaced; an idle receiver has nobody waiting. */
    open fun withParked(since: Long?): SessionState = this

    data object Advertising : SessionState()

    /** TCP accepted at [since]; waiting for HELLO. */
    data class Handshaking(val since: Long, override val parkedSince: Long? = null) : SessionState() {
        override fun withParked(since: Long?): SessionState = copy(parkedSince = since)
    }

    /**
     * ADR-007: [hello] (intent user) arrived at [since] while the app was not shown; the app was asked
     * to come to the foreground, and [hello] is answered once it is shown.
     */
    data class AwaitingForeground(
        val hello: SessionEvent.HelloReceived,
        val since: Long,
        override val parkedSince: Long? = null,
    ) : SessionState() {
        override fun withParked(since: Long?): SessionState = copy(parkedSince = since)
    }

    /** Unknown sender [senderId] ([senderName], from its HELLO): [pin] is on screen since [since]. */
    data class ShowingPin(
        val senderId: String,
        val senderName: String,
        val pin: String,
        val nonce: Nonce,
        val attemptsLeft: Int,
        val since: Long,
        override val parkedSince: Long? = null,
    ) : SessionState(teardown = listOf(Effect.HidePin)) {
        override fun withParked(since: Long?): SessionState = copy(parkedSince = since)
    }

    /**
     * [lastFrameAt]: last frame received (heartbeat); [lastPingSentAt]: our last PING (keepalive);
     * [rtt]: what the PONGs to our PINGs measured (docs/protocol.md §4.10).
     */
    data class Connected(
        val senderId: String,
        val lastFrameAt: Long,
        val lastPingSentAt: Long,
        override val parkedSince: Long? = null,
        val rtt: RttEstimator = RttEstimator(),
    ) : SessionState() {
        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)

        override fun withParked(since: Long?): SessionState = copy(parkedSince = since)
    }

    /** [lastReportAt]: when the last RECEIVER_REPORT was due (or the stream began), for the 1 s report schedule. */
    data class Streaming(
        val senderId: String,
        val config: StreamConfig,
        val lastFrameAt: Long,
        val lastPingSentAt: Long,
        val lastReportAt: Long = lastFrameAt,
        override val parkedSince: Long? = null,
        val rtt: RttEstimator = RttEstimator(),
    ) : SessionState(teardown = listOf(Effect.StopMedia)) {
        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)

        override fun withParked(since: Long?): SessionState = copy(parkedSince = since)
    }
}

/** What the control connection (or the timer) reports to the session. */
sealed class SessionEvent(
    /** True for every control frame received from the connected sender (heartbeat, §2.3). */
    val fromPeer: Boolean = true,
) {
    /** The first (and only accepted) sender opened a control connection. */
    data object ClientConnected : SessionEvent(fromPeer = false)

    data class HelloReceived(
        val protocolVersion: Int,
        val senderId: String,
        val senderName: String,
        val pairingToken: String?,
        /** Why it connects; a HELLO without `intent` (an older sender) means [HelloIntent.USER]. */
        val intent: HelloIntent = HelloIntent.USER,
    ) : SessionEvent()

    data class PairConfirmReceived(val proof: String) : SessionEvent()

    data class StreamStartReceived(val config: StreamConfig) : SessionEvent()

    data object StreamStopReceived : SessionEvent()

    /**
     * STREAM_RECONFIGURE: new video settings for the running stream, without a restart. The
     * decoder picks the change up in-band (new SPS/PPS and a keyframe), so the session only
     * records what is now being streamed.
     */
    data class StreamReconfigureReceived(val video: VideoConfig) : SessionEvent()

    data class ByeReceived(val reason: ByeReason) : SessionEvent()

    /** PING{t} from the sender; answered with PONG echoing [t]. */
    data class PingReceived(val t: Long) : SessionEvent()

    /** PONG{t} answering our PING{t}; the round trip is the time since [t]. */
    data class PongReceived(val t: Long) : SessionEvent()

    /** The sender sent a frame the protocol forbids (docs/protocol.md §2.1: oversize, not JSON, missing fields). */
    data object ProtocolErrorReceived : SessionEvent()

    /**
     * A frame of a type this receiver does not know (docs/protocol.md §2.2): ignored for forward
     * compatibility, except inside the handshake.
     */
    data object UnknownMessageReceived : SessionEvent()

    /** Any other control frame (PONG, RECEIVER_REPORT echo, …); it only proves the peer is alive. */
    data object FrameReceived : SessionEvent()

    /** The media adapter opened the UDP receiver asked for by [Effect.StartMedia] on [mediaPort]. */
    data class MediaStarted(val mediaPort: Int) : SessionEvent(fromPeer = false)

    /** One of the receiver's own adapters threw while running an [Effect]; see [Transition]. */
    sealed interface AdapterFailure

    /** [Effect.StartMedia] failed: no media receiver is listening. */
    data object MediaStartFailed : SessionEvent(fromPeer = false), AdapterFailure

    /** [Effect.StopMedia] failed. */
    data object MediaStopFailed : SessionEvent(fromPeer = false), AdapterFailure

    /** [Effect.StoreTrust] failed: the pairing could not be saved. */
    data object TrustStoreFailed : SessionEvent(fromPeer = false), AdapterFailure

    /** Periodic timer; the current time is the `now` passed to [ReceiverSession.transition]. */
    data object Tick : SessionEvent(fromPeer = false)

    /** Another sender connected while a session is already active; it is not read from. */
    data object SecondClientConnected : SessionEvent(fromPeer = false)

    /**
     * The parked sender's first frame, the only one read while it waits, is a HELLO from
     * [senderId] (docs/protocol.md §2.3 "Same sender back", T8.8). The frame itself is still the
     * parked sender's first frame once it is let in.
     */
    data class ParkedHelloRead(val senderId: String) : SessionEvent(fromPeer = false)

    /** [Effect.AdmitParkedClient] made the parked sender the connected one; its frames are read from now on. */
    data object ParkedClientAdmitted : SessionEvent(fromPeer = false)

    /**
     * The receiver itself stops serving (the app left the foreground or is shutting down): the
     * active sender hears BYE user, everything the session started is undone, and no one is admitted.
     */
    data object ReceiverStopped : SessionEvent(fromPeer = false)

    /** The TV app's screen is shown (Android onStart, ADR-007). */
    data object ReceiverShown : SessionEvent(fromPeer = false)

    /**
     * The TV app's screen is no longer shown (Home, another app, the TV going to sleep): an active
     * sender hears BYE user and the media is released, while the receiver keeps serving (ADR-007).
     */
    data object ReceiverHidden : SessionEvent(fromPeer = false)

    /**
     * [Effect.BringToForeground] could not start the app (no "Display over other apps" permission, or
     * the system refused it): the waiting sender hears BYE user.
     */
    data object ForegroundUnavailable : SessionEvent(fromPeer = false)

    /**
     * The video path wants a keyframe (docs/protocol.md §4.3, §4.9). It has already applied the
     * 250 ms limit; the session only decides whether a stream is running to ask.
     */
    data object KeyframeRequested : SessionEvent(fromPeer = false)

    /** The control connection was closed or broke. */
    data object Disconnected : SessionEvent(fromPeer = false)
}

/** What the session asks its adapters (wire, screen, media, trust store) to do. */
sealed interface Effect {
    /** HELLO_ACK: [identity] is who this receiver is; [nonce] is set only for pairing_required. */
    data class SendHelloAck(val status: HelloStatus, val identity: ReceiverIdentity, val nonce: Nonce? = null) : Effect

    /** Show [pin] on the TV, e.g. "Pair with [senderName]". */
    data class ShowPin(val pin: String, val senderName: String) : Effect

    data object HidePin : Effect

    data class SendPairResult(val ok: Boolean, val pairingToken: String?, val attemptsLeft: Int) : Effect

    data class StoreTrust(val senderId: String, val pairingToken: String) : Effect

    /** Open the UDP media receiver for [config]; the adapter answers [SessionEvent.MediaStarted]. */
    data class StartMedia(val config: StreamConfig) : Effect

    /** STREAM_STARTED{mediaPort}: tells the sender where to send UDP media. */
    data class SendStreamStarted(val mediaPort: Int) : Effect

    data object StopMedia : Effect

    data class SendBye(val reason: ByeReason) : Effect

    /**
     * Hold the sender that just connected ([SessionEvent.SecondClientConnected]) without reading
     * from it, until the session lets it in, turns it away or drops it.
     */
    data object ParkSecondClient : Effect

    /** Send BYE{reason:"busy"} to the sender that just connected and close only its connection. */
    data object RejectSecondClient : Effect

    /** Send BYE{reason:"busy"} to the parked sender and close only its connection. */
    data object RejectParkedClient : Effect

    /**
     * The parked sender becomes the connected one (the previous connection is already closed):
     * start reading its frames, those it sent while waiting first. Answered by
     * [SessionEvent.ParkedClientAdmitted].
     */
    data object AdmitParkedClient : Effect

    /** Hang up on the parked sender without a word (the receiver is stopping). */
    data object DropParkedClient : Effect

    data object CloseConnection : Effect

    /**
     * Start the TV app's screen from the background (ADR-007). The adapter answers
     * [SessionEvent.ForegroundUnavailable] when it may not or cannot; the app reports
     * [SessionEvent.ReceiverShown] once it is shown.
     */
    data object BringToForeground : Effect

    /** Keepalive PING{t} to the sender (docs/protocol.md §2.3: each side, every 1 s). */
    data class SendPing(val t: Long) : Effect

    /** PONG{t} echoing the t of a received PING. */
    data class SendPong(val t: Long) : Effect

    /** KEYFRAME_REQUEST{} (docs/protocol.md §4.3): the picture cannot continue before the next keyframe. */
    data object SendKeyframeRequest : Effect

    /**
     * RECEIVER_REPORT is due (docs/protocol.md §4.8). The counts belong to the media adapter, which
     * collects what it has seen since the previous report.
     */
    data object SendReceiverReport : Effect
}

/**
 * The next [state] and the [effects] that get there. Adapters run the effects in order. An
 * adapter that answers with an event of its own ([SessionEvent.MediaStarted], or an
 * [SessionEvent.AdapterFailure] when it threw) ends the batch: the effects after it are not
 * run, and that event is fed to the session before any other input. That is how e.g. a
 * PAIR_RESULT is never sent for a pairing the trust store failed to save.
 */
data class Transition(
    val state: SessionState,
    val effects: List<Effect> = emptyList(),
    /** The receiver-wide pairing back-off after this transition, to pass to the next one. */
    val backoff: PairingBackoff,
    /** What the person at the TV should be told about this transition, if anything. */
    val notice: ReceiverNotice? = null,
    /** Whether the TV app is shown after this transition, to pass to the next one (ADR-007). */
    val presence: ReceiverPresence,
)

/**
 * Why a session ended badly, in the terms of the error screens (not of the wire). Ending well, such
 * as the sender's own BYE, a stopped stream or a cancelled pairing, tells the person nothing.
 */
sealed interface ReceiverNotice {
    /** Pairing was refused; while the ADR-006 lock lasts, [retryAfterMs] says for how much longer. */
    data class PairingFailed(val retryAfterMs: Long?) : ReceiverNotice

    /** The sender speaks another protocol version. */
    data object VersionMismatch : ReceiverNotice

    /** A second sender was turned away while a session is active. */
    data object Busy : ReceiverNotice

    /** A connected or streaming sender went away without saying goodbye (silence, reset, protocol error). */
    data object ConnectionLost : ReceiverNotice
}
