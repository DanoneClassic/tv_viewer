package dev.tvcast.domain

import dev.tvcast.domain.SessionEvent.AdapterFailure
import dev.tvcast.domain.SessionEvent.ByeReceived
import dev.tvcast.domain.SessionEvent.ClientConnected
import dev.tvcast.domain.SessionEvent.Disconnected
import dev.tvcast.domain.SessionEvent.ForegroundUnavailable
import dev.tvcast.domain.SessionEvent.HelloReceived
import dev.tvcast.domain.SessionEvent.KeyframeRequested
import dev.tvcast.domain.SessionEvent.MediaStarted
import dev.tvcast.domain.SessionEvent.PairConfirmReceived
import dev.tvcast.domain.SessionEvent.ParkedClientAdmitted
import dev.tvcast.domain.SessionEvent.ParkedHelloRead
import dev.tvcast.domain.SessionEvent.PingReceived
import dev.tvcast.domain.SessionEvent.PongReceived
import dev.tvcast.domain.SessionEvent.ProtocolErrorReceived
import dev.tvcast.domain.SessionEvent.ReceiverHidden
import dev.tvcast.domain.SessionEvent.ReceiverShown
import dev.tvcast.domain.SessionEvent.ReceiverStopped
import dev.tvcast.domain.SessionEvent.SecondClientConnected
import dev.tvcast.domain.SessionEvent.StreamStartReceived
import dev.tvcast.domain.SessionEvent.StreamReconfigureReceived
import dev.tvcast.domain.SessionEvent.StreamStopReceived
import dev.tvcast.domain.SessionEvent.Tick
import dev.tvcast.domain.SessionEvent.UnknownMessageReceived
import dev.tvcast.domain.SessionState.Advertising
import dev.tvcast.domain.SessionState.AwaitingForeground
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
     * drop it by accident. [presence] is whether the TV app is shown (ADR-007), kept the same way
     * through [Transition.presence].
     */
    fun transition(
        state: SessionState,
        event: SessionEvent,
        now: Long,
        backoff: PairingBackoff,
        presence: ReceiverPresence,
    ): Transition {
        val current = backoff.asOf(now)
        val presenceAfter = presence.after(event)
        val next = when (event) {
            SecondClientConnected -> secondClient(state, now)
            ParkedClientAdmitted -> Next(state.withParked(null))
            is ParkedHelloRead -> sameSenderBack(state, event.senderId, now)
            ReceiverStopped -> stopped(state)
            else -> {
                val ended = active(state, event, now, current, presenceAfter)
                parkedAfter(state.parkedSince, event, ended, now).copy(wasLost = isLost(state, event, ended.state))
            }
        }
        val backoffAfter = next.backoff ?: current
        return Transition(next.state, next.effects, backoffAfter, noticeOf(next, backoffAfter, now), presenceAfter)
    }

    /** The error to show the person for [next], if it is one (the wire reasons map to the TV's error screens). */
    private fun noticeOf(next: Next, backoff: PairingBackoff, now: Long): ReceiverNotice? = when {
        Effect.SendBye(ByeReason.PAIRING_FAILED) in next.effects ->
            ReceiverNotice.PairingFailed(backoff.lockRemainingMs(now).takeIf { it > 0 })
        Effect.SendBye(ByeReason.VERSION_MISMATCH) in next.effects -> ReceiverNotice.VersionMismatch
        Effect.RejectSecondClient in next.effects || Effect.RejectParkedClient in next.effects -> ReceiverNotice.Busy
        next.wasLost -> ReceiverNotice.ConnectionLost
        else -> null
    }

    /** A live session that ended on its own account: not by the sender's goodbye, and not by us stopping or hiding. */
    private fun isLost(before: SessionState, event: SessionEvent, after: SessionState): Boolean =
        (before is Connected || before is Streaming) && after == Advertising && event !is ByeReceived && event != ReceiverHidden

    /**
     * What a handler decided: like [Transition], but [backoff] is null unless the handler settled a
     * proof (only a PAIR_CONFIRM on the PIN screen does), so a handler that does not mention the
     * back-off leaves it as it was instead of resetting it.
     */
    private data class Next(
        val state: SessionState,
        val effects: List<Effect> = emptyList(),
        val backoff: PairingBackoff? = null,
        val wasLost: Boolean = false,
    )

    private fun active(
        state: SessionState,
        event: SessionEvent,
        now: Long,
        backoff: PairingBackoff,
        presence: ReceiverPresence,
    ): Next = dispatch(if (event.fromPeer) state.heardFromPeer(now) else state, event, Context(now, backoff, presence))

    /** What every state handler may need besides the state and the event. */
    private data class Context(val now: Long, val backoff: PairingBackoff, val presence: ReceiverPresence)

    /**
     * One session at a time, but a sender that connects while another is active is parked rather
     * than refused: see [RECONNECT_GRACE_MILLIS]. Only one waits; any further sender is refused.
     */
    private fun secondClient(state: SessionState, now: Long): Next = when {
        state == Advertising -> Next(state)
        state.parkedSince == null -> Next(state.withParked(now), listOf(Effect.ParkSecondClient))
        else -> Next(state, listOf(Effect.RejectSecondClient))
    }

    /**
     * docs/protocol.md §2.3 "Same sender back": a waiting sender that says HELLO as the very sender
     * the active session serves is that sender come back, and the active session its dead
     * connection. It ends at once, as a dropped connection would but without a word to anyone (no
     * BYE to a connection nobody reads, no error on screen), and the waiting sender is let in.
     * Anyone else keeps waiting out the grace.
     */
    private fun sameSenderBack(state: SessionState, senderId: String, now: Long): Next {
        if (state.parkedSince == null || senderOf(state) != senderId) return Next(state)
        return parkedAfter(state.parkedSince, ParkedHelloRead(senderId), closed(state), now)
    }

    private fun senderOf(state: SessionState): String? = when (state) {
        is ShowingPin -> state.senderId
        is Connected -> state.senderId
        is Streaming -> state.senderId
        is AwaitingForeground -> state.hello.senderId
        Advertising, is Handshaking -> null
    }

    /**
     * The receiver stops serving (docs/architecture.md "Resilience (T7.3)": the app left the
     * foreground): the active sender hears BYE user, so it ends at once instead of waiting out the
     * heartbeat, and may come back once the TV serves again. A parked sender was never served, so it
     * is only hung up on.
     */
    private fun stopped(state: SessionState): Next {
        if (state == Advertising) return Next(Advertising)
        return Next(Advertising, state.teardown + Effect.SendBye(ByeReason.USER) + Effect.CloseConnection + dropParked(state))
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
    private fun parkedAfter(parkedSince: Long?, event: SessionEvent, result: Next, now: Long): Next = when {
        parkedSince == null -> result
        result.state == Advertising ->
            result.copy(Handshaking(since = now, parkedSince = parkedSince), result.effects + Effect.AdmitParkedClient)
        event == Tick && isOverdue(parkedSince, RECONNECT_GRACE_MILLIS, now) ->
            result.copy(result.state.withParked(null), result.effects + Effect.RejectParkedClient)
        else -> result.copy(state = result.state.withParked(parkedSince))
    }

    private fun dispatch(state: SessionState, event: SessionEvent, at: Context): Next =
        when (state) {
            Advertising -> advertising(event, at.now)
            is Handshaking -> handshaking(state, event, at)
            is AwaitingForeground -> awaitingForeground(state, event, at)
            is ShowingPin -> showingPin(state, event, at.now, at.backoff)
            is Connected -> connected(state, event, at.now)
            is Streaming -> streaming(state, event, at.now)
        }

    private fun advertising(event: SessionEvent, now: Long): Next = when (event) {
        ClientConnected -> Next(Handshaking(since = now))
        // The session already ended, but the failure cut its batch short: make sure it is closed.
        is AdapterFailure -> Next(Advertising, listOf(Effect.CloseConnection))
        else -> Next(Advertising)
    }

    private fun handshaking(state: Handshaking, event: SessionEvent, at: Context): Next =
        when (event) {
            is HelloReceived -> helloAsShown(event, at)
            UnknownMessageReceived -> protocolError(state)
            Tick -> closeAfter(state, state.since, HANDSHAKE_TIMEOUT_MS, at.now)
            // Nothing was started yet; its HELLO, when it comes, meets the app hidden.
            ReceiverHidden -> Next(state)
            else -> anyActive(state, event)
        }

    /** ADR-007: only a shown app answers a HELLO; a hidden one is brought forward for the user, never for a retry. */
    private fun helloAsShown(received: HelloReceived, at: Context): Next = when (at.presence.answer(received.intent)) {
        HelloAnswer.HANDSHAKE -> hello(received, at.now, at.backoff)
        HelloAnswer.BRING_TO_FOREGROUND -> Next(AwaitingForeground(received, since = at.now), listOf(Effect.BringToForeground))
        HelloAnswer.NOT_NOW -> notNow()
    }

    /**
     * The sender waits for the app to come forward: shown in time, its HELLO is answered as usual;
     * not shown within [FOREGROUND_WAIT_MS], or not allowed to come forward, it hears BYE user.
     */
    private fun awaitingForeground(state: AwaitingForeground, event: SessionEvent, at: Context): Next =
        when (event) {
            ReceiverShown -> hello(state.hello, at.now, at.backoff)
            ForegroundUnavailable -> notNow()
            Tick -> if (isOverdue(state.since, FOREGROUND_WAIT_MS, at.now)) notNow() else Next(state)
            UnknownMessageReceived -> protocolError(state)
            ReceiverHidden -> Next(state)
            else -> anyActive(state, event)
        }

    /** BYE user to a sender the TV cannot serve now (its app is not shown); nothing was started for it. */
    private fun notNow(): Next = Next(Advertising, listOf(Effect.SendBye(ByeReason.USER), Effect.CloseConnection))

    private fun hello(hello: HelloReceived, now: Long, backoff: PairingBackoff): Next = when {
        hello.protocolVersion != identity.protocolVersion -> versionMismatch()
        isTrusted(hello.senderId, hello.pairingToken) ->
            Next(connectedAt(hello.senderId, now), listOf(Effect.SendHelloAck(HelloStatus.OK, identity)))
        backoff.isLocked(now) -> pairingLocked()
        else -> startPairing(hello, now, backoff.attemptsLeft)
    }

    /**
     * docs/protocol.md §2.4 "Back-off": no pairing window opens while locked. The sender hears the
     * same BYE as after a failed window (the Mac already handles it), with no HELLO_ACK and no PIN.
     */
    private fun pairingLocked(): Next =
        Next(Advertising, listOf(Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection))

    private fun versionMismatch(): Next = Next(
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
    private fun startPairing(hello: HelloReceived, now: Long, attemptsLeft: Int): Next {
        val pin = pins.next()
        val nonce = nonces.next()
        return Next(
            ShowingPin(hello.senderId, hello.senderName, pin, nonce, attemptsLeft = attemptsLeft, since = now),
            listOf(
                Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, identity, nonce),
                Effect.ShowPin(pin, hello.senderName),
            ),
        )
    }

    private fun showingPin(state: ShowingPin, event: SessionEvent, now: Long, backoff: PairingBackoff): Next =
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
    private fun pairConfirm(state: ShowingPin, proof: String, now: Long, backoff: PairingBackoff): Next {
        if (verifier.verify(state.pin, state.nonce, state.senderId, proof)) return paired(state, now)
        val attemptsLeft = state.attemptsLeft - 1
        val result = Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = attemptsLeft)
        if (attemptsLeft > 0) {
            return Next(state.copy(attemptsLeft = attemptsLeft), listOf(result), backoff.wrongProof(now))
        }
        return Next(
            Advertising,
            listOf(result, Effect.HidePin, Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection),
            backoff.failed(now),
        )
    }

    /** A successful pairing; it resets the back-off. */
    private fun paired(state: ShowingPin, now: Long): Next {
        val token = tokens.next()
        return Next(
            connectedAt(state.senderId, now),
            listOf(
                Effect.HidePin,
                Effect.StoreTrust(state.senderId, token),
                Effect.SendPairResult(ok = true, pairingToken = token, attemptsLeft = state.attemptsLeft),
            ),
            PairingBackoff(),
        )
    }

    private fun connected(state: Connected, event: SessionEvent, now: Long): Next = when (event) {
        is StreamStartReceived -> Next(
            Streaming(state.senderId, event.config, lastFrameAt = now, lastPingSentAt = state.lastPingSentAt, rtt = state.rtt),
            listOf(Effect.StartMedia(event.config)),
        )
        is PongReceived -> Next(state.copy(rtt = state.rtt.withSample(now - event.t)))
        Tick -> liveTick(state, state.lastFrameAt, state.lastPingSentAt, now) { state.copy(lastPingSentAt = now) }
        else -> anyActive(state, event)
    }

    private fun streaming(state: Streaming, event: SessionEvent, now: Long): Next = when (event) {
        StreamStopReceived -> Next(
            Connected(state.senderId, lastFrameAt = now, lastPingSentAt = state.lastPingSentAt, rtt = state.rtt),
            listOf(Effect.StopMedia),
        )
        is PongReceived -> Next(state.copy(rtt = state.rtt.withSample(now - event.t)))
        is MediaStarted -> Next(state, listOf(Effect.SendStreamStarted(event.mediaPort)))
        is StreamReconfigureReceived -> Next(state.copy(config = state.config.copy(video = event.video)))
        KeyframeRequested -> Next(state, listOf(Effect.SendKeyframeRequest))
        Tick -> streamingTick(state, now)
        else -> anyActive(state, event)
    }

    /** The live tick plus RECEIVER_REPORT once a second (docs/protocol.md §4.8), unless the peer was just dropped. */
    private fun streamingTick(state: Streaming, now: Long): Next {
        val live = liveTick(state, state.lastFrameAt, state.lastPingSentAt, now) { state.copy(lastPingSentAt = now) }
        val still = live.state as? Streaming ?: return live
        if (now - still.lastReportAt < REPORT_INTERVAL_MS) return live
        return live.copy(state = still.copy(lastReportAt = now), effects = live.effects + Effect.SendReceiverReport)
    }

    /** The PIN wait is exempt from the heartbeat and handshake timeouts but lasts at most 120 s. */
    private fun pinWaitTick(state: ShowingPin, now: Long): Next =
        if (isOverdue(state.since, PIN_WAIT_TIMEOUT_MS, now)) {
            Next(Advertising, state.teardown + Effect.SendBye(ByeReason.TIMEOUT) + Effect.CloseConnection)
        } else {
            Next(state)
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
    ): Next = when {
        isOverdue(lastFrameAt, HEARTBEAT_TIMEOUT_MS, now) -> closed(state)
        now - lastPingSentAt >= PING_INTERVAL_MS -> Next(pinged(), listOf(Effect.SendPing(t = now)))
        else -> Next(state)
    }

    /** The peer is considered gone: undo what the state started and close, without a BYE. */
    private fun closeAfter(state: SessionState, since: Long, limitMs: Long, now: Long): Next =
        if (isOverdue(since, limitMs, now)) closed(state) else Next(state)

    private fun closed(state: SessionState) = Next(Advertising, state.teardown + Effect.CloseConnection)

    /** Exactly at the limit is still in time (docs/protocol.md §2.3; receiver_session.feature boundaries). */
    private fun isOverdue(since: Long, limitMs: Long, now: Long): Boolean = now - since > limitMs

    /** Events every non-advertising state handles the same way. */
    private fun anyActive(state: SessionState, event: SessionEvent): Next = when (event) {
        is ByeReceived -> Next(Advertising, state.teardown + Effect.CloseConnection)
        // ADR-007: the person left the app; the session ends as when the receiver stops, but the receiver keeps serving.
        ReceiverHidden -> Next(Advertising, state.teardown + Effect.SendBye(ByeReason.USER) + Effect.CloseConnection)
        Disconnected -> Next(Advertising, state.teardown)
        is PingReceived -> Next(state, listOf(Effect.SendPong(t = event.t)))
        ProtocolErrorReceived -> protocolError(state)
        // The protocol has no "internal error" reason; protocol_error is the closest one.
        is AdapterFailure -> protocolError(state)
        else -> Next(state)
    }

    /** docs/protocol.md §2.1: undo what the state started, tell the sender BYE protocol_error, close. */
    private fun protocolError(state: SessionState) = Next(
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

        /** ADR-007: how long a sender waits for the app to come to the foreground before it hears BYE user. */
        private const val FOREGROUND_WAIT_MS = 3_000L

        /** docs/protocol.md §2.3 "Handshake timeout". */
        private const val HANDSHAKE_TIMEOUT_MS = 5_000L

        /** docs/protocol.md §2.3 "Keepalive": no frame of any type for 3 s. */
        private const val HEARTBEAT_TIMEOUT_MS = 3_000L

        /** docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s. */
        private const val PING_INTERVAL_MS = 1_000L

        /** docs/protocol.md §4.8: RECEIVER_REPORT every 1 s while streaming. */
        private const val REPORT_INTERVAL_MS = 1_000L

        /** docs/protocol.md §2.3: the PIN wait lasts up to 120 s. */
        private const val PIN_WAIT_TIMEOUT_MS = 120_000L
    }
}
