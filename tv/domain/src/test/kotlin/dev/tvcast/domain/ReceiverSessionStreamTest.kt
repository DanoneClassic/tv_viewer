package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Companion.CONFIG
import dev.tvcast.domain.support.SessionHarness.Companion.KNOWN_SENDER
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/** docs/protocol.md §2.2–2.3: STREAM_START → STREAM_STARTED{mediaPort}, and STREAM_RECONFIGURE while streaming. */
class ReceiverSessionStreamTest {

    private val tv = SessionHarness()

    private val smaller = VideoConfig(codec = "h264", width = 1280, height = 720, fps = 30, bitrate = 4_000_000)

    @Test
    fun `STREAM_START opens the media receiver and then announces its port in STREAM_STARTED`() {
        val tv = SessionHarness(mediaPort = 51_234).toConnected(at = 0)

        tv.startStream(at = 10)

        assertThat(tv.effects).containsExactly(Effect.StartMedia(CONFIG), Effect.SendStreamStarted(mediaPort = 51_234))
        assertThat(tv.effects.filterIsInstance<Effect.SendStreamStarted>().single().mediaPort).isEqualTo(51_234)
        assertThat(tv.state).isEqualTo(SessionState.Streaming(KNOWN_SENDER, CONFIG, lastFrameAt = 10, lastPingSentAt = 0))
        assertThat(tv.mediaRunningWith).isEqualTo(CONFIG)
    }

    @ParameterizedTest
    @ValueSource(strings = ["advertising", "handshaking", "showingPin", "connected"])
    fun `a media port reported when no stream is starting is not announced`(state: String) {
        tv.toState(state)
        val before = tv.state

        tv.on(SessionEvent.MediaStarted(mediaPort = 51_234))

        assertThat(tv.state).isEqualTo(before)
        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `STREAM_RECONFIGURE while streaming switches to the new video settings and keeps the audio`() {
        tv.toStreaming(at = 0).on(SessionEvent.StreamReconfigureReceived(smaller), at = 500)

        assertThat(tv.state).isEqualTo(
            SessionState.Streaming(
                KNOWN_SENDER,
                config = StreamConfig(smaller, CONFIG.audio),
                lastFrameAt = 500,
                lastPingSentAt = 0,
                lastReportAt = 0,
            ),
        )
        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `a second STREAM_RECONFIGURE replaces the first`() {
        val lower = smaller.copy(bitrate = 2_000_000)
        tv.toStreaming().on(SessionEvent.StreamReconfigureReceived(smaller)).on(SessionEvent.StreamReconfigureReceived(lower))

        assertThat((tv.state as SessionState.Streaming).config.video).isEqualTo(lower)
    }

    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin", "connected"])
    fun `STREAM_RECONFIGURE without a running stream changes nothing`(state: String) {
        tv.toState(state)
        val before = tv.state

        tv.on(SessionEvent.StreamReconfigureReceived(smaller))

        assertThat(tv.state).isEqualTo(before)
        assertThat(tv.effects).isEmpty()
    }
}
