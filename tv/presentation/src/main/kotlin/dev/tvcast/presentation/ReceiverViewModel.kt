package dev.tvcast.presentation

import dev.tvcast.domain.SessionState
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn

/** What the TV shows; one screen per case. */
sealed interface ReceiverUiState {
    data class Idle(val deviceName: String) : ReceiverUiState

    data class Pairing(val pin: String, val senderName: String) : ReceiverUiState

    data object Connected : ReceiverUiState

    data object Streaming : ReceiverUiState
}

/**
 * Binds the screens to the receiver session's state. It only translates: the session decides
 * when a PIN is shown or a sender is connected.
 */
class ReceiverViewModel(
    session: StateFlow<SessionState>,
    private val deviceName: String,
    scope: CoroutineScope,
) {
    val ui: StateFlow<ReceiverUiState> = session
        .map(::toUi)
        .stateIn(scope, SharingStarted.Eagerly, toUi(session.value))

    private fun toUi(state: SessionState): ReceiverUiState = when (state) {
        is SessionState.ShowingPin -> ReceiverUiState.Pairing(state.pin, state.senderName)
        is SessionState.Connected -> ReceiverUiState.Connected
        is SessionState.Streaming -> ReceiverUiState.Streaming
        SessionState.Advertising, is SessionState.Handshaking -> ReceiverUiState.Idle(deviceName)
    }
}
