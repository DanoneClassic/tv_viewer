package dev.tvcast.presentation

import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.StreamMetrics
import dev.tvcast.domain.VideoConfig
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** docs/protocol.md §4.10: the debug HUD is hidden by default, toggled by the person, and only ever shown while streaming. */
@OptIn(ExperimentalCoroutinesApi::class)
class ReceiverViewModelHudTest {
    private val session = MutableStateFlow<SessionState>(SessionState.Advertising)
    private val metrics = MutableStateFlow<StreamMetrics?>(null)

    private val config = StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), audio = null)
    private val streaming = SessionState.Streaming("mac-1", config, lastFrameAt = 0, lastPingSentAt = 0)
    private val connected = SessionState.Connected("mac-1", lastFrameAt = 0, lastPingSentAt = 0)

    private val sample = StreamMetrics(
        rttMs = 4,
        decodeMs = 6,
        jitterMs = 2,
        fps = 59.9,
        bitrateMbps = 11.8,
        lossPercent = 0.0,
        frameAgeMs = 8,
    )

    private fun TestScope.viewModel() =
        ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope, metrics = metrics)

    private fun ReceiverViewModel.hud(): ReceiverUiState.Hud? = (ui.value as? ReceiverUiState.Streaming)?.hud

    @Test
    fun `the HUD is hidden by default`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = streaming
        metrics.value = sample

        assertThat(vm.hud()).isNull()
    }

    @Test
    fun `toggling shows the HUD, and again hides it`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming

        vm.toggleHud()
        assertThat(vm.hud()).isNotNull()

        vm.toggleHud()
        assertThat(vm.hud()).isNull()
    }

    @Test
    fun `the HUD shows no numbers until the first report period is measured`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming

        vm.toggleHud()

        assertThat(vm.hud()).isEqualTo(ReceiverUiState.Hud(metrics = null))
    }

    @Test
    fun `a visible HUD follows the metrics`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming
        vm.toggleHud()

        metrics.value = sample
        assertThat(vm.hud()).isEqualTo(ReceiverUiState.Hud(sample))

        val next = sample.copy(fps = 30.0)
        metrics.value = next
        assertThat(vm.hud()).isEqualTo(ReceiverUiState.Hud(next))
    }

    @Test
    fun `a HUD shown after metrics arrived has them at once`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming
        metrics.value = sample

        vm.toggleHud()

        assertThat(vm.hud()).isEqualTo(ReceiverUiState.Hud(sample))
    }

    @Test
    fun `the streaming screen keeps its hint while the HUD comes and goes`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming

        vm.toggleHud()

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Streaming(hintVisible = true, hud = ReceiverUiState.Hud(null)))
    }

    @Test
    fun `toggling outside a stream changes nothing, and does not arm the next stream`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        vm.toggleHud()
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))

        session.value = connected
        vm.toggleHud()
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Connected)

        session.value = streaming
        assertThat(vm.hud()).isNull()
    }

    @Test
    fun `every stream starts with the HUD hidden`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming
        vm.toggleHud()

        session.value = connected
        session.value = streaming

        assertThat(vm.hud()).isNull()
    }

    @Test
    fun `the HUD is gone with the stream`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming
        vm.toggleHud()

        session.value = SessionState.Advertising

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV"))
    }

    @Test
    fun `metrics that end with the stream leave a visible HUD without numbers`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming
        metrics.value = sample
        vm.toggleHud()

        metrics.value = null

        assertThat(vm.hud()).isEqualTo(ReceiverUiState.Hud(null))
    }
}
