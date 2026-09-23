package dev.tvcast.domain

import dev.tvcast.domain.SessionEvent.ClientConnected
import dev.tvcast.domain.SessionEvent.HelloReceived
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
        is ShowingPin -> Transition(state)
        is Connected -> connected(state, event, now)
        is Streaming -> Transition(state)
    }

    private fun advertising(event: SessionEvent, now: Long): Transition = when (event) {
        ClientConnected -> Transition(Handshaking(since = now))
        else -> Transition(Advertising)
    }

    private fun handshaking(state: Handshaking, event: SessionEvent, now: Long): Transition = when (event) {
        is HelloReceived -> Transition(
            Connected(event.senderId, lastFrameAt = now),
            listOf(Effect.SendHelloAck(HelloStatus.OK)),
        )
        else -> Transition(state)
    }

    private fun connected(state: Connected, event: SessionEvent, now: Long): Transition = when (event) {
        is StreamStartReceived -> Transition(
            Streaming(state.senderId, event.config, lastFrameAt = now),
            listOf(Effect.StartMedia(event.config)),
        )
        else -> Transition(state)
    }
}
