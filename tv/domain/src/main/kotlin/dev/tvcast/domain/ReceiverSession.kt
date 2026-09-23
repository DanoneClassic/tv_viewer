package dev.tvcast.domain

import dev.tvcast.domain.SessionEvent.ByeReceived
import dev.tvcast.domain.SessionEvent.ClientConnected
import dev.tvcast.domain.SessionEvent.Disconnected
import dev.tvcast.domain.SessionEvent.HelloReceived
import dev.tvcast.domain.SessionEvent.PairConfirmReceived
import dev.tvcast.domain.SessionEvent.SecondClientConnected
import dev.tvcast.domain.SessionEvent.StreamStartReceived
import dev.tvcast.domain.SessionState.Advertising
import dev.tvcast.domain.SessionState.Connected
import dev.tvcast.domain.SessionState.Handshaking
import dev.tvcast.domain.SessionState.ShowingPin
import dev.tvcast.domain.SessionState.Streaming

class ReceiverSession(
    private val trustStore: TrustStore,
    private val pins: PinGenerator,
    private val nonces: NonceGenerator,
    private val tokens: TokenGenerator,
    private val verifier: PairingVerifier,
) {
    fun transition(state: SessionState, event: SessionEvent, now: Long): Transition = when (state) {
        Advertising -> advertising(event, now)
        is Handshaking -> handshaking(state, event, now)
        is ShowingPin -> showingPin(state, event, now)
        is Connected -> connected(state, event, now)
        is Streaming -> anyActive(state, event)
    }

    private fun advertising(event: SessionEvent, now: Long): Transition = when (event) {
        ClientConnected -> Transition(Handshaking(since = now))
        else -> Transition(Advertising)
    }

    private fun handshaking(state: Handshaking, event: SessionEvent, now: Long): Transition = when (event) {
        is HelloReceived -> hello(event, now)
        else -> anyActive(state, event)
    }

    private fun hello(hello: HelloReceived, now: Long): Transition =
        if (isTrusted(hello.senderId, hello.pairingToken)) {
            Transition(Connected(hello.senderId, lastFrameAt = now), listOf(Effect.SendHelloAck(HelloStatus.OK)))
        } else {
            startPairing(hello.senderId, now)
        }

    private fun isTrusted(senderId: String, presented: String?): Boolean {
        val stored = trustStore.get(senderId) ?: return false
        return constantTimeEquals(stored.encodeToByteArray(), (presented ?: return false).encodeToByteArray())
    }

    private fun startPairing(senderId: String, now: Long): Transition {
        val pin = pins.next()
        val nonce = nonces.next()
        return Transition(
            ShowingPin(senderId, pin, nonce, attemptsLeft = PAIRING_ATTEMPTS, since = now),
            listOf(Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, nonce), Effect.ShowPin(pin)),
        )
    }

    private fun showingPin(state: ShowingPin, event: SessionEvent, now: Long): Transition = when (event) {
        is PairConfirmReceived -> pairConfirm(state, event.proof, now)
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
            Connected(state.senderId, lastFrameAt = now),
            listOf(
                Effect.HidePin,
                Effect.StoreTrust(state.senderId, token),
                Effect.SendPairResult(ok = true, pairingToken = token, attemptsLeft = state.attemptsLeft),
            ),
        )
    }

    private fun connected(state: Connected, event: SessionEvent, now: Long): Transition = when (event) {
        is StreamStartReceived -> Transition(
            Streaming(state.senderId, event.config, lastFrameAt = now),
            listOf(Effect.StartMedia(event.config)),
        )
        else -> anyActive(state, event)
    }

    /** Events every non-advertising state handles the same way. */
    private fun anyActive(state: SessionState, event: SessionEvent): Transition = when (event) {
        is ByeReceived -> Transition(Advertising, state.teardown + Effect.CloseConnection)
        Disconnected -> Transition(Advertising, state.teardown)
        SecondClientConnected -> Transition(state, listOf(Effect.RejectSecondClient))
        else -> Transition(state)
    }

    private companion object {
        /** docs/protocol.md §2.4: 3 attempts per nonce. */
        const val PAIRING_ATTEMPTS = 3
    }
}
