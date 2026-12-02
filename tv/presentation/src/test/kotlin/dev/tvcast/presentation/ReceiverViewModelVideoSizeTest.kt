package dev.tvcast.presentation

import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.domain.VideoSize
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * T8.2, docs/protocol.md §4.7: the size the picture is fitted by. The decoder's own word on what it
 * shows wins; until it has spoken, the size the sender announced in STREAM_START stands in.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class ReceiverViewModelVideoSizeTest {
    private val session = MutableStateFlow<SessionState>(SessionState.Advertising)
    private val decoded = MutableStateFlow<VideoSize?>(null)

    private fun streaming(width: Int = 1920, height: Int = 1240, lastFrameAt: Long = 0) = SessionState.Streaming(
        "mac-1",
        StreamConfig(VideoConfig("h264", width, height, 60, 8_000_000), audio = null),
        lastFrameAt = lastFrameAt,
        lastPingSentAt = 0,
    )

    private val connected = SessionState.Connected("mac-1", lastFrameAt = 0, lastPingSentAt = 0)

    private fun TestScope.viewModel() =
        ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope, decodedVideoSize = decoded)

    @Test
    fun `there is no picture to fit while no stream runs`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        assertThat(vm.videoSize.value).isNull()

        session.value = connected

        assertThat(vm.videoSize.value).isNull()
    }

    @Test
    fun `a new stream is fitted by the size it announced`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        session.value = streaming(1920, 1240)

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(1920, 1240))
    }

    @Test
    fun `the size the decoder reports wins over the announced one`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming(1920, 1240)

        decoded.value = VideoSize(1920, 1200)

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(1920, 1200))
    }

    @Test
    fun `a running stream's own updates keep the decoder's size`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming(lastFrameAt = 0)
        decoded.value = VideoSize(1920, 1200)

        session.value = streaming(lastFrameAt = 1_000)

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(1920, 1200))
    }

    @Test
    fun `a reconfigured stream is fitted by its new size until the decoder reports`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming(1920, 1240)

        session.value = streaming(1280, 800)

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(1280, 800))
    }

    @Test
    fun `a decoder that stops reporting hands back to the announced size`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming(1920, 1240)
        decoded.value = VideoSize(1920, 1200)

        decoded.value = null

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(1920, 1240))
    }

    @Test
    fun `the picture size is gone with the stream`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming()
        decoded.value = VideoSize(1920, 1200)

        session.value = SessionState.Advertising

        assertThat(vm.videoSize.value).isNull()
    }

    @Test
    fun `the next stream does not inherit the previous decoder's size`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = streaming(1920, 1240)
        decoded.value = VideoSize(1920, 1240)
        session.value = connected

        session.value = streaming(2560, 1600)

        assertThat(vm.videoSize.value).isEqualTo(VideoSize(2560, 1600))
    }
}
