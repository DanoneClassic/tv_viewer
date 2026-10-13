package dev.tvcast.domain

import dev.tvcast.domain.SessionEvent.AdapterFailure
import dev.tvcast.domain.SessionEvent.ByeReceived
import dev.tvcast.domain.SessionEvent.ClientConnected
import dev.tvcast.domain.SessionEvent.Disconnected
import dev.tvcast.domain.SessionEvent.HelloReceived
import dev.tvcast.domain.SessionEvent.MediaStarted
import dev.tvcast.domain.SessionEvent.PairConfirmReceived
import dev.tvcast.domain.SessionEvent.ParkedClientAdmitted
import dev.tvcast.domain.SessionEvent.PingReceived
import dev.tvcast.domain.SessionEvent.ProtocolErrorReceived
import dev.tvcast.domain.SessionEvent.ReceiverStopped
import dev.tvcast.domain.SessionEvent.SecondClientConnected
import dev.tvcast.domain.SessionEvent.StreamStartReceived
import dev.tvcast.domain.SessionEvent.StreamReconfigureReceived
import dev.tvcast.domain.SessionEvent.StreamStopReceived
import dev.tvcast.domain.SessionEvent.Tick
import dev.tvcast.domain.SessionEvent.UnknownMessageReceived
import dev.tvcast.domain.SessionState.Advertising
import dev.tvcast.domain.SessionState.Connected
import dev.tvcast.domain.SessionState.Handshaking
import dev.tvcast.domain.SessionState.ShowingPin
import dev.tvcast.domain.SessionState.Streaming

/**
 * The receiver's session state machine (docs/architecture.md "ReceiverSession (TV)",
 * docs/protocol.md §2.3–2.4) as a pure function: `(state, event, now, backoff) → (state, effects, backoff)`.
 *
 * It holds no mutable state and reads no clock: the caller keeps the current state (and the
 * receiver-wide [PairingBackoff], which outlives every session),
 * feeds every control-channel event plus a periodic [SessionEvent.Tick] with a
 * monotonic `now` in ms, and executes the returned [Effect]s through its adapters.
 * Each state has its own small handler; events shared by all live states (BYE, disconnect,
 * the sender's protocol errors, failures of the receiver's own adapters) are handled once in
 * [anyActive]. A second sender, which waits out the reconnect grace beside whatever the active
 * session does, is handled around the states, in [transition]. The adapters only translate;
 * every decision is made here.
 */
class ReceiverSession(
    private val identity: ReceiverIdentity,
    private val trustStore: TrustStore,
    private val pins: PinGenerator,
    private val nonces: NonceGenerator,
    private val tokens: TokenGenerator,
    private val verifier: PairingVerifier,
) {
    /**
     * [backoff] is the receiver-wide pairing back-off (docs/protocol.md §2.4) as the previous
     * transition left it (a fresh receiver starts from `PairingBackoff()`); the caller keeps
     * [Transition.backoff] for the next call, across sessions. It has no default, so no caller can
     * drop it by accident.
     */
    fun transition(
        state: SessionState,
        event: SessionEvent,
        now: Long,
        backoff: PairingBackoff,
    ): Transition {
        val current = backoff.asOf(now)
        val result = when (event) {
            SecondClientConnected -> secondClient(state, now)
            ParkedClientAdmitted -> Transition(state.withParked(null))
            ReceiverStopped -> Transition(Advertising, state.teardown + dropParked(state))
            else -> parkedAfter(state.parkedSince, event, active(state, event, now, current), now)
        }
        // Only a PAIR_CONFIRM on the PIN screen (a proof, right or wrong) moves the back-off.
        return if (state is ShowingPin && event is PairConfirmReceived) result else result.copy(backoff = current)
    }

    private fun active(state: SessionState, event: SessionEvent, now: Long, backoff: PairingBackoff): Transition =
        dispatch(if (event.fromPeer) state.heardFromPeer(now) else state, event, now, backoff)

    /**
     * One session at a time, but a sender that connects while another is active is parked rather
     * than refused: see [RECONNECT_GRACE_MILLIS]. Only one waits; any further sender is refused.
     */
    private fun secondClient(state: SessionState, now: Long): Transition = when {
        state == Advertising -> Transition(state)
        state.parkedSince == null -> Transition(state.withParked(now), listOf(Effect.ParkSecondClient))
        else -> Transition(state, listOf(Effect.RejectSecondClient))
    }

    private fun dropParked(state: SessionState): List<Effect> =
        if (state.parkedSince == null) emptyList() else listOf(Effect.DropParkedClient)

    /**
     * What becomes of a sender parked since [parkedSince] once the active session has handled
     * [event] ([result]): it is let in as a fresh connection when that session ended (so its
     * handshake deadline starts now), turned away as busy by the first tick after the grace, and
     * otherwise keeps waiting, whatever state the active session moved to.
     *
     * Letting it in only finishes when the adapter answers [ParkedClientAdmitted], so until then the
     * new [Handshaking] keeps [parkedSince]: should the old session's teardown fail and cut the
     * batch short, the failure ends that session again (closing the old connection, which is still
     * the current one) and the parked sender is let in once more.
     */
    private fun parkedAfter(parkedSince: Long?, event: SessionEvent, result: Transition, now: Long): Transition = when {
        parkedSince == null -> result
        result.state == Advertising ->
            result.copy(Handshaking(since = now, parkedSince = parkedSince), result.effects + Effect.AdmitParkedClient)
        event == Tick && isOverdue(parkedSince, RECONNECT_GRACE_MILLIS, now) ->
            result.copy(result.state.withParked(null), result.effects + Effect.RejectParkedClient)
        else -> result.copy(state = result.state.withParked(parkedSince))
    }

    private fun dispatch(state: SessionState, event: SessionEvent, now: Long, backoff: PairingBackoff): Transition =
        when (state) {
            Advertising -> advertising(event, now)
            is Handshaking -> handshaking(state, event, now, backoff)
            is ShowingPin -> showingPin(state, event, now, backoff)
            is Connected -> connected(state, event, now)
            is Streaming -> streaming(state, event, now)
        }

    private fun advertising(event: SessionEvent, now: Long): Transition = when (event) {
        ClientConnected -> Transition(Handshaking(since = now))
        // The session already ended, but the failure cut its batch short: make sure it is closed.
        is AdapterFailure -> Transition(Advertising, listOf(Effect.CloseConnection))
        else -> Transition(Advertising)
    }

    private fun handshaking(state: Handshaking, event: SessionEvent, now: Long, backoff: PairingBackoff): Transition =
        when (event) {
            is HelloReceived -> hello(event, now, backoff)
            UnknownMessageReceived -> protocolError(state)
            Tick -> closeAfter(state, state.since, HANDSHAKE_TIMEOUT_MS, now)
            else -> anyActive(state, event)
        }

    private fun hello(hello: HelloReceived, now: Long, backoff: PairingBackoff): Transition = when {
        hello.protocolVersion != identity.protocolVersion -> versionMismatch()
        isTrusted(hello.senderId, hello.pairingToken) ->
            Transition(connectedAt(hello.senderId, now), listOf(Effect.SendHelloAck(HelloStatus.OK, identity)))
        backoff.isLocked(now) -> pairingLocked()
        else -> startPairing(hello, now, backoff.attemptsLeft)
    }

    /**
     * docs/protocol.md §2.4 "Back-off": no pairing window opens while locked. The sender hears the
     * same BYE as after a failed window (the Mac already handles it), with no HELLO_ACK and no PIN.
     */
    private fun pairingLocked(): Transition =
        Transition(Advertising, listOf(Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection))

    private fun versionMismatch(): Transition = Transition(
        Advertising,
        listOf(
            Effect.SendHelloAck(HelloStatus.VERSION_MISMATCH, identity),
            Effect.SendBye(ByeReason.VERSION_MISMATCH),
            Effect.CloseConnection,
        ),
    )

    private fun isTrusted(senderId: String, presented: String?): Boolean {
        val stored = trustStore.get(senderId) ?: return false
        return constantTimeEquals(stored.encodeToByteArray(), (presented ?: return false).encodeToByteArray())
    }

    /** A new window, with only the [attemptsLeft] that earlier windows did not spend (docs/protocol.md §2.4). */
    private fun startPairing(hello: HelloReceived, now: Long, attemptsLeft: Int): Transition {
        val pin = pins.next()
        val nonce = nonces.next()
        return Transition(
            ShowingPin(hello.senderId, hello.senderName, pin, nonce, attemptsLeft = attemptsLeft, since = now),
            listOf(
                Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, identity, nonce),
                Effect.ShowPin(pin, hello.senderName),
            ),
        )
    }

    private fun showingPin(state: ShowingPin, event: SessionEvent, now: Long, backoff: PairingBackoff): Transition =
        when (event) {
            is PairConfirmReceived -> pairConfirm(state, event.proof, now, backoff)
            UnknownMessageReceived -> protocolError(state)
            Tick -> pinWaitTick(state, now)
            else -> anyActive(state, event)
        }

    /**
     * A success resets the back-off; a wrong proof is counted receiver-wide, and the one that uses up
     * the window's last attempt is a failure.
     */
    private fun pairConfirm(state: ShowingPin, proof: String, now: Long, backoff: PairingBackoff): Transition {
        if (verifier.verify(state.pin, state.nonce, state.senderId, proof)) return paired(state, now)
        val attemptsLeft = state.attemptsLeft - 1
        val result = Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = attemptsLeft)
        if (attemptsLeft > 0) {
            return Transition(state.copy(attemptsLeft = attemptsLeft), listOf(result), backoff.wrongProof(now))
        }
        return Transition(
            Advertising,
            listOf(result, Effect.HidePin, Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection),
            backoff.failed(now),
        )
    }

    /** A successful pairing; its [Transition.backoff] is the reset one. */
    private fun paired(state: ShowingPin, now: Long): Transition {
        val token = tokens.next()
        return Transition(
            connectedAt(state.senderId, now),
            listOf(
                Effect.HidePin,
                Effect.StoreTrust(state.senderId, token),
                Effect.SendPairResult(ok = true, pairingToken = token, attemptsLeft = state.attemptsLeft),
            ),
            PairingBackoff(),
        )
    }

    private fun connected(state: Connected, event: SessionEvent, now: Long): Transition = when (event) {
        is StreamStartReceived -> Transition(
            Streaming(state.senderId, event.config, lastFrameAt = now, lastPingSentAt = state.lastPingSentAt),
            listOf(Effect.StartMedia(event.config)),
        )
        Tick -> liveTick(state, state.lastFrameAt, state.lastPingSentAt, now) { state.copy(lastPingSentAt = now) }
        else -> anyActive(state, event)
    }

    private fun streaming(state: Streaming, event: SessionEvent, now: Long): Transition = when (event) {
        StreamStopReceived -> Transition(
            Connected(state.senderId, lastFrameAt = now, lastPingSentAt = state.lastPingSentAt),
            listOf(Effect.StopMedia),
        )
        is MediaStarted -> Transition(state, listOf(Effect.SendStreamStarted(event.mediaPort)))
        is StreamReconfigureReceived -> Transition(state.copy(config = state.config.copy(video = event.video)))
        Tick -> liveTick(state, state.lastFrameAt, state.lastPingSentAt, now) { state.copy(lastPingSentAt = now) }
        else -> anyActive(state, event)
    }

    /** The PIN wait is exempt from the heartbeat and handshake timeouts but lasts at most 120 s. */
    private fun pinWaitTick(state: ShowingPin, now: Long): Transition =
        if (isOverdue(state.since, PIN_WAIT_TIMEOUT_MS, now)) {
            Transition(Advertising, state.teardown + Effect.SendBye(ByeReason.TIMEOUT) + Effect.CloseConnection)
        } else {
            Transition(state)
        }

    /** A fresh live session: the heartbeat and the PING schedule both start now. */
    private fun connectedAt(senderId: String, now: Long) = Connected(senderId, lastFrameAt = now, lastPingSentAt = now)

    /** Connected/Streaming tick: drop a silent peer, otherwise PING once a second. */
    private fun liveTick(
        state: SessionState,
        lastFrameAt: Long,
        lastPingSentAt: Long,
        now: Long,
        pinged: () -> SessionState,
    ): Transition = when {
        isOverdue(lastFrameAt, HEARTBEAT_TIMEOUT_MS, now) -> closed(state)
        now - lastPingSentAt >= PING_INTERVAL_MS -> Transition(pinged(), listOf(Effect.SendPing(t = now)))
        else -> Transition(state)
    }

    /** The peer is considered gone: undo what the state started and close, without a BYE. */
    private fun closeAfter(state: SessionState, since: Long, limitMs: Long, now: Long): Transition =
        if (isOverdue(since, limitMs, now)) closed(state) else Transition(state)

    private fun closed(state: SessionState) = Transition(Advertising, state.teardown + Effect.CloseConnection)

    /** Exactly at the limit is still in time (docs/protocol.md §2.3; receiver_session.feature boundaries). */
    private fun isOverdue(since: Long, limitMs: Long, now: Long): Boolean = now - since > limitMs

    /** Events every non-advertising state handles the same way. */
    private fun anyActive(state: SessionState, event: SessionEvent): Transition = when (event) {
        is ByeReceived -> Transition(Advertising, state.teardown + Effect.CloseConnection)
        Disconnected -> Transition(Advertising, state.teardown)
        is PingReceived -> Transition(state, listOf(Effect.SendPong(t = event.t)))
        ProtocolErrorReceived -> protocolError(state)
        // The protocol has no "internal error" reason; protocol_error is the closest one.
        is AdapterFailure -> protocolError(state)
        else -> Transition(state)
    }

    /** docs/protocol.md §2.1: undo what the state started, tell the sender BYE protocol_error, close. */
    private fun protocolError(state: SessionState) = Transition(
        Advertising,
        state.teardown + Effect.SendBye(ByeReason.PROTOCOL_ERROR) + Effect.CloseConnection,
    )

    companion object {
        /**
         * docs/protocol.md §2.3: how long a sender that connects while another is active waits for
         * that one to leave before it hears BYE busy. A Mac that hangs up and reconnects sends its
         * BYE (or FIN) first, yet the receiver can see the new connection before it has read that
         * goodbye; event ordering alone must not tell a returning sender that the TV is busy. Far
         * longer than reading a goodbye already on its way takes, even on a busy TV, and well under
         * the sender's 5 s wait for HELLO_ACK.
         */
        const val RECONNECT_GRACE_MILLIS = 500L

        /** docs/protocol.md §2.3 "Handshake timeout". */
        private const val HANDSHAKE_TIMEOUT_MS = 5_000L

        /** docs/protocol.md §2.3 "Keepalive": no frame of any type for 3 s. */
        private const val HEARTBEAT_TIMEOUT_MS = 3_000L

        /** docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s. */
        private const val PING_INTERVAL_MS = 1_000L

        /** docs/protocol.md §2.3: the PIN wait lasts up to 120 s. */
        private const val PIN_WAIT_TIMEOUT_MS = 120_000L
    }
}
