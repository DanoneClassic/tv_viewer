package dev.tvcast.domain

import dev.tvcast.domain.SessionEvent.AdapterFailure
import dev.tvcast.domain.SessionEvent.ByeReceived
import dev.tvcast.domain.SessionEvent.ClientConnected
import dev.tvcast.domain.SessionEvent.Disconnected
import dev.tvcast.domain.SessionEvent.HelloReceived
import dev.tvcast.domain.SessionEvent.MediaStarted
import dev.tvcast.domain.SessionEvent.PairConfirmReceived
import dev.tvcast.domain.SessionEvent.PingReceived
import dev.tvcast.domain.SessionEvent.ProtocolErrorReceived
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
 * docs/protocol.md §2.3–2.4) as a pure function: `(state, event, now) → (state, effects)`.
 *
 * It holds no mutable state and reads no clock: the caller keeps the current state,
 * feeds every control-channel event plus a periodic [SessionEvent.Tick] with a
 * monotonic `now` in ms, and executes the returned [Effect]s through its adapters.
 * Each state has its own small handler; events shared by all live states (BYE, disconnect,
 * second client, the sender's protocol errors, failures of the receiver's own adapters) are
 * handled once in [anyActive]. The adapters only translate; every decision is made here.
 */
class ReceiverSession(
    private val identity: ReceiverIdentity,
    private val trustStore: TrustStore,
    private val pins: PinGenerator,
    private val nonces: NonceGenerator,
    private val tokens: TokenGenerator,
    private val verifier: PairingVerifier,
) {
    fun transition(state: SessionState, event: SessionEvent, now: Long): Transition =
        dispatch(if (event.fromPeer) state.heardFromPeer(now) else state, event, now)

    private fun dispatch(state: SessionState, event: SessionEvent, now: Long): Transition = when (state) {
        Advertising -> advertising(event, now)
        is Handshaking -> handshaking(state, event, now)
        is ShowingPin -> showingPin(state, event, now)
        is Connected -> connected(state, event, now)
        is Streaming -> streaming(state, event, now)
    }

    private fun advertising(event: SessionEvent, now: Long): Transition = when (event) {
        ClientConnected -> Transition(Handshaking(since = now))
        // The session already ended, but the failure cut its batch short: make sure it is closed.
        is AdapterFailure -> Transition(Advertising, listOf(Effect.CloseConnection))
        else -> Transition(Advertising)
    }

    private fun handshaking(state: Handshaking, event: SessionEvent, now: Long): Transition = when (event) {
        is HelloReceived -> hello(event, now)
        UnknownMessageReceived -> protocolError(state)
        Tick -> closeAfter(state, state.since, HANDSHAKE_TIMEOUT_MS, now)
        else -> anyActive(state, event)
    }

    private fun hello(hello: HelloReceived, now: Long): Transition = when {
        hello.protocolVersion != identity.protocolVersion -> versionMismatch()
        isTrusted(hello.senderId, hello.pairingToken) ->
            Transition(connectedAt(hello.senderId, now), listOf(Effect.SendHelloAck(HelloStatus.OK, identity)))
        else -> startPairing(hello, now)
    }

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

    private fun startPairing(hello: HelloReceived, now: Long): Transition {
        val pin = pins.next()
        val nonce = nonces.next()
        return Transition(
            ShowingPin(hello.senderId, hello.senderName, pin, nonce, attemptsLeft = PAIRING_ATTEMPTS, since = now),
            listOf(
                Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, identity, nonce),
                Effect.ShowPin(pin, hello.senderName),
            ),
        )
    }

    private fun showingPin(state: ShowingPin, event: SessionEvent, now: Long): Transition = when (event) {
        is PairConfirmReceived -> pairConfirm(state, event.proof, now)
        UnknownMessageReceived -> protocolError(state)
        Tick -> pinWaitTick(state, now)
        else -> anyActive(state, event)
    }

    private fun pairConfirm(state: ShowingPin, proof: String, now: Long): Transition {
        if (verifier.verify(state.pin, state.nonce, state.senderId, proof)) return paired(state, now)
        val attemptsLeft = state.attemptsLeft - 1
        val result = Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = attemptsLeft)
        if (attemptsLeft > 0) return Transition(state.copy(attemptsLeft = attemptsLeft), listOf(result))
        return Transition(
            Advertising,
            listOf(result, Effect.HidePin, Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection),
        )
    }

    private fun paired(state: ShowingPin, now: Long): Transition {
        val token = tokens.next()
        return Transition(
            connectedAt(state.senderId, now),
            listOf(
                Effect.HidePin,
                Effect.StoreTrust(state.senderId, token),
                Effect.SendPairResult(ok = true, pairingToken = token, attemptsLeft = state.attemptsLeft),
            ),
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
        SecondClientConnected -> Transition(state, listOf(Effect.RejectSecondClient))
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

    private companion object {
        /** docs/protocol.md §2.4: 3 attempts per nonce. */
        const val PAIRING_ATTEMPTS = 3

        /** docs/protocol.md §2.3 "Handshake timeout". */
        const val HANDSHAKE_TIMEOUT_MS = 5_000L

        /** docs/protocol.md §2.3 "Keepalive": no frame of any type for 3 s. */
        const val HEARTBEAT_TIMEOUT_MS = 3_000L

        /** docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s. */
        const val PING_INTERVAL_MS = 1_000L

        /** docs/protocol.md §2.3: the PIN wait lasts up to 120 s. */
        const val PIN_WAIT_TIMEOUT_MS = 120_000L
    }
}
