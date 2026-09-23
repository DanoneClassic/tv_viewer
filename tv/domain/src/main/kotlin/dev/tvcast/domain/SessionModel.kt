package dev.tvcast.domain

/** HELLO_ACK status values (docs/protocol.md §2.2). */
enum class HelloStatus { OK, PAIRING_REQUIRED, VERSION_MISMATCH }

/** BYE reasons (docs/protocol.md §2.2). */
enum class ByeReason { USER, PROTOCOL_ERROR, TIMEOUT, VERSION_MISMATCH, PAIRING_FAILED, BUSY }

/**
 * Receiver session states (docs/architecture.md "ReceiverSession (TV)").
 * Timestamps are monotonic milliseconds supplied by the caller.
 */
sealed interface SessionState {
    /** Effects that undo what this state started (screen, media) when the session ends. */
    val teardown: List<Effect> get() = emptyList()

    /** This state after a frame from the peer arrived at [now]; only live sessions track it. */
    fun heardFromPeer(now: Long): SessionState = this

    data object Advertising : SessionState

    /** TCP accepted at [since]; waiting for HELLO. */
    data class Handshaking(val since: Long) : SessionState

    /** Unknown sender [senderId]: [pin] is on screen since [since]. */
    data class ShowingPin(
        val senderId: String,
        val pin: String,
        val nonce: Nonce,
        val attemptsLeft: Int,
        val since: Long,
    ) : SessionState {
        override val teardown: List<Effect> get() = listOf(Effect.HidePin)
    }

    data class Connected(val senderId: String, val lastFrameAt: Long) : SessionState {
        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)
    }

    data class Streaming(val senderId: String, val config: StreamConfig, val lastFrameAt: Long) : SessionState {
        override val teardown: List<Effect> get() = listOf(Effect.StopMedia)

        override fun heardFromPeer(now: Long): SessionState = copy(lastFrameAt = now)
    }
}

/** What the control connection (or the timer) reports to the session. */
sealed interface SessionEvent {
    /** True for every control frame received from the connected sender (heartbeat, §2.3). */
    val fromPeer: Boolean get() = true

    /** The first (and only accepted) sender opened a control connection. */
    data object ClientConnected : SessionEvent {
        override val fromPeer: Boolean get() = false
    }

    data class HelloReceived(
        val protocolVersion: Int,
        val senderId: String,
        val senderName: String,
        val pairingToken: String?,
    ) : SessionEvent

    data class PairConfirmReceived(val proof: String) : SessionEvent

    data class StreamStartReceived(val config: StreamConfig) : SessionEvent

    data object StreamStopReceived : SessionEvent

    data class ByeReceived(val reason: ByeReason) : SessionEvent

    /** Any other control frame (PING, PONG, …); it only proves the peer is alive. */
    data object FrameReceived : SessionEvent

    /** Periodic timer; the current time is the `now` passed to [ReceiverSession.transition]. */
    data object Tick : SessionEvent {
        override val fromPeer: Boolean get() = false
    }

    /** Another sender connected while a session is already active. */
    data object SecondClientConnected : SessionEvent {
        override val fromPeer: Boolean get() = false
    }

    /** The control connection was closed or broke. */
    data object Disconnected : SessionEvent {
        override val fromPeer: Boolean get() = false
    }
}

/** What the session asks its adapters (wire, screen, media, trust store) to do. */
sealed interface Effect {
    data class SendHelloAck(val status: HelloStatus, val nonce: Nonce? = null) : Effect

    data class ShowPin(val pin: String) : Effect

    data object HidePin : Effect

    data class SendPairResult(val ok: Boolean, val pairingToken: String?, val attemptsLeft: Int) : Effect

    data class StoreTrust(val senderId: String, val pairingToken: String) : Effect

    /** Open the UDP media receiver for [config]; the adapter answers STREAM_STARTED{mediaPort}. */
    data class StartMedia(val config: StreamConfig) : Effect

    data object StopMedia : Effect

    data class SendBye(val reason: ByeReason) : Effect

    /** Send BYE{reason:"busy"} to the extra sender and close only its connection. */
    data object RejectSecondClient : Effect

    data object CloseConnection : Effect
}

data class Transition(val state: SessionState, val effects: List<Effect> = emptyList())
