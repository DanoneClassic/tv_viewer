package dev.tvcast.presentation

import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamMetrics
import dev.tvcast.domain.VideoSize
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.launch

/** What the TV shows; one screen per case. */
sealed interface ReceiverUiState {
    /** [askAutoStart]: show the one-time prompt for the permission that lets a Mac open this app (ADR-007). */
    data class Idle(val deviceName: String, val askAutoStart: Boolean = false) : ReceiverUiState

    data class Pairing(val pin: String, val senderName: String) : ReceiverUiState

    data object Connected : ReceiverUiState

    /**
     * Full-screen video; [hintVisible] only for the first moments. Nothing else is drawn over it,
     * except the debug [hud] when the person asked for it (docs/protocol.md §4.10); null when hidden.
     */
    data class Streaming(val hintVisible: Boolean, val hud: Hud? = null) : ReceiverUiState

    /** The debug HUD; [metrics] is null until the first report period has been measured. */
    data class Hud(val metrics: StreamMetrics?)

    /** [retryInSeconds] counts down the pairing lock (docs/adr/ADR-006); null when there is nothing to wait for. */
    data class Error(val kind: ErrorKind, val retryInSeconds: Int?) : ReceiverUiState
}

enum class ErrorKind { PAIRING_FAILED, VERSION_MISMATCH, BUSY, CONNECTION_LOST }

/**
 * Binds the screens to the receiver session's state and notices. It only translates: the session
 * decides when a PIN is shown or a sender is connected; this decides how long a hint or an error
 * stays up, in the scope's (virtual) time.
 *
 * An error only ever takes the place of the idle screen. A PIN, the connected screen and above all
 * the picture of a running stream are never interrupted by one.
 */
class ReceiverViewModel(
    private val session: StateFlow<SessionState>,
    private val deviceName: String,
    private val scope: CoroutineScope,
    notices: Flow<ReceiverNotice> = emptyFlow(),
    metrics: Flow<StreamMetrics?> = emptyFlow(),
    /** What the decoder says its pictures measure (T8.2); null when it has not said (yet). */
    decodedVideoSize: Flow<VideoSize?> = emptyFlow(),
    /** The permission the idle screen asks for once (ADR-007); null when there is none to ask for. */
    private val autoStart: AutoStartPermission? = null,
) {
    private var askAutoStart = shouldAskAutoStart()
    private var latest: SessionState = SessionState.Advertising
    private var error: ReceiverUiState.Error? = null
    private var hintVisible = false
    private var hudVisible = false
    private var latestMetrics: StreamMetrics? = null
    private var decoded: VideoSize? = null
    private var hintJob: Job? = null
    private var errorJob: Job? = null

    private val state = MutableStateFlow<ReceiverUiState>(ReceiverUiState.Idle(deviceName))
    val ui: StateFlow<ReceiverUiState> = state.asStateFlow()

    private val video = MutableStateFlow<VideoSize?>(null)

    /**
     * The size of the picture the screen fits and centres (docs/protocol.md §4.7), null while no
     * stream runs: the decoder's word once it has spoken, the size announced in STREAM_START until then.
     */
    val videoSize: StateFlow<VideoSize?> = video.asStateFlow()

    init {
        onSession(session.value)
        scope.launch { session.collect(::onSession) }
        scope.launch { notices.collect(::onNotice) }
        scope.launch { metrics.collect(::onMetrics) }
        scope.launch { decodedVideoSize.collect(::onDecodedVideoSize) }
    }

    /**
     * The person asked to show or hide the debug HUD (a long press of DPAD center). It only exists
     * on a running stream, so outside one this does nothing; every stream starts with it hidden.
     */
    fun toggleHud() {
        if (latest !is SessionState.Streaming) return
        hudVisible = !hudVisible
        publish()
    }

    /** The person answered the prompt (opened the setting, or not now): it is not shown again. */
    fun autoStartAnswered() {
        autoStart?.markAnswered()
        refreshAutoStart()
    }

    /** The screen is shown again (perhaps back from Settings with the permission granted). */
    fun refreshAutoStart() {
        askAutoStart = shouldAskAutoStart()
        publish()
    }

    private fun shouldAskAutoStart(): Boolean = autoStart?.let { !it.wasAnswered() && !it.isGranted() } ?: false

    private fun onMetrics(next: StreamMetrics?) {
        latestMetrics = next
        if (hudVisible) publish()
    }

    private fun onDecodedVideoSize(next: VideoSize?) {
        decoded = next
        publishVideoSize()
    }

    private fun onSession(next: SessionState) {
        val streamBegan = next is SessionState.Streaming && latest !is SessionState.Streaming
        latest = next
        when {
            streamBegan -> showHint()
            next !is SessionState.Streaming -> hideHint()
        }
        if (next !is SessionState.Streaming) {
            hudVisible = false
            // The decoder of the next stream has not said anything yet.
            decoded = null
        }
        if (!isIdle(next)) clearError()
        publish()
    }

    private fun onNotice(notice: ReceiverNotice) {
        if (!isIdle(latest)) return
        errorJob?.cancel()
        errorJob = scope.launch { showError(notice) }
    }

    private fun showHint() {
        hintVisible = true
        hintJob?.cancel()
        hintJob = scope.launch {
            delay(HINT_MS)
            hintVisible = false
            publish()
        }
    }

    private fun hideHint() {
        hintJob?.cancel()
        hintVisible = false
    }

    private suspend fun showError(notice: ReceiverNotice) {
        val kind = notice.kind()
        var left = (notice as? ReceiverNotice.PairingFailed)?.retryAfterMs
        if (left == null) {
            show(ReceiverUiState.Error(kind, retryInSeconds = null))
            delay(ERROR_MS)
        } else {
            while (left > 0) {
                val seconds = (left + MS_PER_SECOND - 1) / MS_PER_SECOND
                show(ReceiverUiState.Error(kind, retryInSeconds = seconds.toInt()))
                // Wait until the display would show one second less.
                val untilNextSecond = left - (seconds - 1) * MS_PER_SECOND
                delay(untilNextSecond)
                left -= untilNextSecond
            }
        }
        clearError()
        publish()
    }

    private fun show(shown: ReceiverUiState.Error) {
        error = shown
        publish()
    }

    private fun clearError() {
        errorJob?.cancel()
        error = null
    }

    private fun publish() {
        state.value = render()
        publishVideoSize()
    }

    private fun publishVideoSize() {
        val stream = latest as? SessionState.Streaming
        video.value = stream?.let { decoded ?: VideoSize(it.config.video.width, it.config.video.height) }
    }

    private fun render(): ReceiverUiState = when (val current = latest) {
        is SessionState.Streaming -> ReceiverUiState.Streaming(hintVisible, hud = if (hudVisible) ReceiverUiState.Hud(latestMetrics) else null)
        is SessionState.ShowingPin -> ReceiverUiState.Pairing(current.pin, current.senderName)
        is SessionState.Connected -> ReceiverUiState.Connected
        // A sender waiting for the app to come forward (ADR-007) is answered as soon as it is shown.
        SessionState.Advertising, is SessionState.Handshaking, is SessionState.AwaitingForeground ->
            error ?: ReceiverUiState.Idle(deviceName, askAutoStart)
    }

    private fun isIdle(current: SessionState) = current is SessionState.Advertising || current is SessionState.Handshaking

    private fun ReceiverNotice.kind(): ErrorKind = when (this) {
        is ReceiverNotice.PairingFailed -> ErrorKind.PAIRING_FAILED
        ReceiverNotice.VersionMismatch -> ErrorKind.VERSION_MISMATCH
        ReceiverNotice.Busy -> ErrorKind.BUSY
        ReceiverNotice.ConnectionLost -> ErrorKind.CONNECTION_LOST
    }

    private companion object {
        /** The "connected" hint over the first picture: long enough to read, short enough to forget. */
        const val HINT_MS = 2_000L
        const val ERROR_MS = 6_000L
        const val MS_PER_SECOND = 1_000L
    }
}
