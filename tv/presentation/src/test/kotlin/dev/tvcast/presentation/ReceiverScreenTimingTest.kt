package dev.tvcast.presentation

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/** What is on the TV and for how long: the streaming hint and the error screens, in virtual time. */
@OptIn(ExperimentalCoroutinesApi::class)
class ReceiverScreenTimingTest {
    private val session = MutableStateFlow<SessionState>(SessionState.Advertising)
    private val notices = MutableSharedFlow<ReceiverNotice>(extraBufferCapacity = 8)
    private val idle = ReceiverUiState.Idle("Living Room TV")

    private fun TestScope.viewModel() =
        ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope, notices = notices)

    private val config = StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), audio = null)

    private fun streaming(lastFrameAt: Long = 0) = SessionState.Streaming("mac-1", config, lastFrameAt, lastPingSentAt = 0)

    private fun showingPin() = SessionState.ShowingPin("mac-1", "Mac", "1234", Nonce("n"), 3, 0)

    private fun TestScope.advance(ms: Long) {
        advanceTimeBy(ms)
        runCurrent()
    }

    // ---- the streaming hint ----

    @Test
    fun `a stream starts with the hint on screen`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = streaming()

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = true))
    }

    @Test
    fun `the hint is on screen for two seconds and then gone`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()

        advance(1_999)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = true))

        advance(1)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = false))
    }

    @Test
    fun `the hint does not come back while the same stream goes on`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()
        advance(2_000)

        session.value = streaming(lastFrameAt = 2_500)
        advance(5_000)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = false))
    }

    @Test
    fun `a new stream gets its own two seconds of hint`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()
        advance(1_500)
        session.value = SessionState.Connected("mac-1", 0, 0)

        session.value = streaming()
        advance(1_500)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = true))
        advance(500)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = false))
    }

    @Test
    fun `leaving the stream shows the next screen at once`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()

        session.value = SessionState.Advertising

        assertThat(vm.ui.value).isEqualTo(idle)
    }

    // ---- errors ----

    @Test
    fun `a pairing lock counts down the seconds until the person can try again`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        notices.emit(ReceiverNotice.PairingFailed(retryAfterMs = 30_000))
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.PAIRING_FAILED, retryInSeconds = 30))

        advance(1_000)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.PAIRING_FAILED, retryInSeconds = 29))

        advance(28_000)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.PAIRING_FAILED, retryInSeconds = 1))
    }

    @Test
    fun `a part of a second left still counts as a second`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        notices.emit(ReceiverNotice.PairingFailed(retryAfterMs = 2_500))

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.PAIRING_FAILED, retryInSeconds = 3))
        advance(500)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.PAIRING_FAILED, retryInSeconds = 2))
    }

    @Test
    fun `the screen goes back to idle when the lock is over`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        notices.emit(ReceiverNotice.PairingFailed(retryAfterMs = 30_000))

        advance(29_999)
        assertThat(vm.ui.value).isInstanceOf(ReceiverUiState.Error::class.java)

        advance(1)
        assertThat(vm.ui.value).isEqualTo(idle)
    }

    @ParameterizedTest(name = "{0} is shown as {1} for 6 s")
    @CsvSource(
        "PairingFailed, PAIRING_FAILED",
        "VersionMismatch, VERSION_MISMATCH",
        "Busy, BUSY",
        "ConnectionLost, CONNECTION_LOST",
    )
    fun `an error without a countdown stays for six seconds`(notice: String, kind: ErrorKind) =
        runTest(UnconfinedTestDispatcher()) {
            val vm = viewModel()

            notices.emit(noticeNamed(notice))
            advance(5_999)
            assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(kind, retryInSeconds = null))

            advance(1)
            assertThat(vm.ui.value).isEqualTo(idle)
        }

    private fun noticeNamed(name: String): ReceiverNotice = when (name) {
        "PairingFailed" -> ReceiverNotice.PairingFailed(retryAfterMs = null)
        "VersionMismatch" -> ReceiverNotice.VersionMismatch
        "Busy" -> ReceiverNotice.Busy
        else -> ReceiverNotice.ConnectionLost
    }

    @Test
    fun `a newer error replaces the old one and has the whole time to itself`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        notices.emit(ReceiverNotice.ConnectionLost)
        advance(4_000)

        notices.emit(ReceiverNotice.VersionMismatch)
        advance(4_000)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.VERSION_MISMATCH, retryInSeconds = null))
        advance(2_000)
        assertThat(vm.ui.value).isEqualTo(idle)
    }

    @Test
    fun `a pairing that starts while an error is shown replaces it for good`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        notices.emit(ReceiverNotice.ConnectionLost)

        session.value = showingPin()
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Pairing("1234", "Mac"))

        session.value = SessionState.Advertising
        assertThat(vm.ui.value).isEqualTo(idle)
    }

    @Test
    fun `a sender that only connects does not hide the error`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        notices.emit(ReceiverNotice.ConnectionLost)

        session.value = SessionState.Handshaking(since = 0)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Error(ErrorKind.CONNECTION_LOST, retryInSeconds = null))
    }

    @Test
    fun `an error that arrives during a stream does not cover the picture`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()
        advance(2_000)

        notices.emit(ReceiverNotice.Busy)
        advance(10_000)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = false))
        session.value = SessionState.Advertising
        assertThat(vm.ui.value).isEqualTo(idle)
    }

    @Test
    fun `an error that arrives while a pin is shown does not take the pin away`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = showingPin()

        notices.emit(ReceiverNotice.Busy)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Pairing("1234", "Mac"))
    }
}
