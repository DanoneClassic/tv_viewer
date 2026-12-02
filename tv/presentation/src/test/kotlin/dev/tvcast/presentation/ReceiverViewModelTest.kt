package dev.tvcast.presentation

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

@OptIn(ExperimentalCoroutinesApi::class)
class ReceiverViewModelTest {
    private val session = MutableStateFlow<SessionState>(SessionState.Advertising)

    private fun TestScope.viewModel() =
        ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope)

    @Test
    fun `starts idle with the device name`() = runTest(UnconfinedTestDispatcher()) {
        assertThat(viewModel().ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))
    }

    @Test
    fun `a sender that has only connected still shows idle`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = SessionState.Handshaking(since = 0)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))
    }

    @Test
    fun `a sender waiting for the app to come to the foreground still shows idle`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = SessionState.AwaitingForeground(SessionEvent.HelloReceived(1, "mac-1", "Mac", "tok"), since = 0)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))
    }

    @Test
    fun `an unknown sender makes the screen show the pin and who is pairing`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = SessionState.ShowingPin(
            senderId = "mac-1",
            senderName = "Danil's MacBook",
            pin = "4829",
            nonce = Nonce("n"),
            attemptsLeft = 3,
            since = 0,
        )

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Pairing(pin = "4829", senderName = "Danil's MacBook"))
    }

    @Test
    fun `screen returns to idle when pairing ends`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = SessionState.ShowingPin("mac-1", "Mac", "1234", Nonce("n"), 3, 0)

        session.value = SessionState.Advertising

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))
    }

    @Test
    fun `a paired or trusted sender shows connected`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = SessionState.Connected("mac-1", lastFrameAt = 0, lastPingSentAt = 0)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Connected)
    }

    @Test
    fun `streaming shows streaming`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = SessionState.Streaming("mac-1", streamConfig, lastFrameAt = 0, lastPingSentAt = 0)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = true))
    }

    private val streamConfig = StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), audio = null)
}
