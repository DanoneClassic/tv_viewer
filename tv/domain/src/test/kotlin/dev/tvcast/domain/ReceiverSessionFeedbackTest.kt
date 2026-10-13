package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/** docs/protocol.md §4.8: RECEIVER_REPORT every 1 s while streaming; §4.3: KEYFRAME_REQUEST on the video path's say. */
class ReceiverSessionFeedbackTest {

    private val tv = SessionHarness()

    @Test
    fun `the next report is due one second after the previous one`() {
        tv.toStreaming(at = 0).tick(1_000)
        assertThat(tv.effects).contains(Effect.SendReceiverReport)

        tv.tick(1_999)
        assertThat(tv.effects).doesNotContain(Effect.SendReceiverReport)

        tv.tick(2_000)
        assertThat(tv.effects).contains(Effect.SendReceiverReport)
    }

    @Test
    fun `a late tick reports once and the schedule restarts from that report`() {
        tv.toStreaming(at = 0).on(SessionEvent.FrameReceived, at = 2_000).tick(2_500)
        assertThat(tv.effects).contains(Effect.SendReceiverReport)

        tv.tick(3_499)
        assertThat(tv.effects).doesNotContain(Effect.SendReceiverReport)
    }

    @Test
    fun `the report and the ping that are due together are both sent`() {
        tv.toStreaming(at = 0).tick(1_000)

        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 1_000), Effect.SendReceiverReport)
    }

    @Test
    fun `the report schedule starts again with every stream`() {
        tv.toStreaming(at = 0).tick(1_000).on(SessionEvent.StreamStopReceived, at = 1_500).startStream(at = 1_600)

        tv.tick(2_599)
        assertThat(tv.effects).doesNotContain(Effect.SendReceiverReport)
        tv.tick(2_600)
        assertThat(tv.effects).contains(Effect.SendReceiverReport)
    }

    @Test
    fun `a stream reconfigured in place keeps its report schedule`() {
        tv.toStreaming(at = 0).on(SessionEvent.StreamReconfigureReceived(SessionHarness.RECONFIGURED_VIDEO), at = 900)

        tv.tick(1_000)

        assertThat(tv.effects).contains(Effect.SendReceiverReport)
    }

    @Test
    fun `a silent peer is dropped instead of reported to`() {
        tv.toStreaming(at = 0).tick(3_001)

        assertThat(tv.effects).doesNotContain(Effect.SendReceiverReport)
    }

    @Test
    fun `a keyframe request while streaming is sent to the sender and changes nothing else`() {
        tv.toStreaming(at = 0)
        val before = tv.state

        tv.on(SessionEvent.KeyframeRequested, at = 10)

        assertThat(tv.effects).containsExactly(Effect.SendKeyframeRequest)
        assertThat(tv.state).isEqualTo(before)
    }

    @ParameterizedTest
    @ValueSource(strings = ["advertising", "handshaking", "showingPin", "connected"])
    fun `a keyframe request with no stream running is dropped`(state: String) {
        tv.toState(state)
        val before = tv.state

        tv.on(SessionEvent.KeyframeRequested)

        assertThat(tv.effects).isEmpty()
        assertThat(tv.state).isEqualTo(before)
    }
}
