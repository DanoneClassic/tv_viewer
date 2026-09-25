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

    data object Advertising : SessionState()

    /** TCP accepted at [since]; waiting for HELLO. */
    data class Handshaking(val since: Long) : SessionState()

    /** Unknown sender [senderId] ([senderName], from its HELLO): [pin] is on screen since [since]. */
    data class ShowingPin(
        val senderId: String,
        val senderName: String,
        val pin: String,
        val nonce: Nonce,
        val attemptsLeft: Int,
        val since: Long,
    ) : SessionState(teardown = listOf(Effect.HidePin))

    /** [lastFrameAt]: last frame received (heartbeat); [lastPingSentAt]: our last PING (keepalive). */
    data class Connected(
        val senderId: String,
        val lastFrameAt: Long,
        val lastPingSentAt: Long,
    ) : SessionState() {
        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)
    }

    data class Streaming(
        val senderId: String,
        val config: StreamConfig,
        val lastFrameAt: Long,
        val lastPingSentAt: Long,
    ) : SessionState(teardown = listOf(Effect.StopMedia)) {
        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)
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

    /** The sender sent a frame the protocol forbids (docs/protocol.md §2.1: oversize, not JSON, missing fields). */
    data object ProtocolErrorReceived : SessionEvent()

    /**
     * A frame of a type this receiver does not know (docs/protocol.md §2.2): ignored for forward
     * compatibility, except inside the handshake.
     */
    data class UnknownMessageReceived(val typeCode: Int) : SessionEvent()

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

    /** Another sender connected while a session is already active. */
    data object SecondClientConnected : SessionEvent(fromPeer = false)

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

    /** Send BYE{reason:"busy"} to the extra sender and close only its connection. */
    data object RejectSecondClient : Effect

    data object CloseConnection : Effect

    /** Keepalive PING{t} to the sender (docs/protocol.md §2.3: each side, every 1 s). */
    data class SendPing(val t: Long) : Effect

    /** PONG{t} echoing the t of a received PING. */
    data class SendPong(val t: Long) : Effect
}

/**
 * The next [state] and the [effects] that get there. Adapters run the effects in order. An
 * adapter that answers with an event of its own ([SessionEvent.MediaStarted], or an
 * [SessionEvent.AdapterFailure] when it threw) ends the batch: the effects after it are not
 * run, and that event is fed to the session before any other input. That is how e.g. a
 * PAIR_RESULT is never sent for a pairing the trust store failed to save.
 */
data class Transition(val state: SessionState, val effects: List<Effect> = emptyList())
