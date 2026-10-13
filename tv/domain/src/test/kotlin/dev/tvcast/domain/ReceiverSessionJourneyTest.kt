package dev.tvcast.domain

import dev.tvcast.domain.support.JcaHmacSha256
import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Companion.NEW_SENDER
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/** End-to-end journeys through the session as the viewer, the sender and the adapters see them. */
class ReceiverSessionJourneyTest {

    private val tv = SessionHarness()

    @Test
    fun `a newly paired sender reconnects later with its issued token and skips the PIN`() {
        tv.toShowingPin(at = 0).confirmCorrectPin(at = 1_000)
        // The sender keeps the token it received on the wire in PAIR_RESULT.
        val issued = tv.effects.filterIsInstance<Effect.SendPairResult>().single().pairingToken
        tv.bye(at = 2_000)

        tv.connect(at = 10_000).hello(NEW_SENDER, issued, at = 10_001)

        assertThat(issued).isNotBlank()
        assertThat(tv.state).isEqualTo(SessionState.Connected(NEW_SENDER, lastFrameAt = 10_001, lastPingSentAt = 10_001))
        assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK, SessionHarness.IDENTITY))
        assertThat(tv.pinOnScreen).isNull()
    }

    @Test
    fun `the PIN is on screen only while pairing is in progress`() {
        tv.toShowingPin(at = 0)
        assertThat(tv.pinOnScreen).isEqualTo("4242")

        tv.confirmCorrectPin(at = 1)
        assertThat(tv.pinOnScreen).isNull()
    }

    @Test
    fun `the media pipeline runs with exactly the format the sender requested`() {
        tv.toStreaming()

        assertThat(describe(tv.mediaRunningWith)).isEqualTo("h264 1920x1080@60 12000000 bps, pcm 48000 Hz x2")
    }

    @Test
    fun `a video-only stream starts media without audio`() {
        val videoOnly = StreamConfig(VideoConfig("h264", 1280, 720, 30, 4_000_000), audio = null)

        tv.toConnected().on(SessionEvent.StreamStartReceived(videoOnly))

        assertThat(describe(tv.mediaRunningWith)).isEqualTo("h264 1280x720@30 4000000 bps, no audio")
    }

    @Test
    fun `media stops when the sender stops the stream`() {
        tv.toStreaming().on(SessionEvent.StreamStopReceived)

        assertThat(tv.mediaRunningWith).isNull()
    }

    @ParameterizedTest(name = "window ended by {0}")
    @ValueSource(strings = ["three wrong proofs", "a dropped connection"])
    fun `reconnecting after a pairing window opens a new nonce, so the old window cannot be replayed`(end: String) {
        tv.toShowingPin(at = 0)
        val oldNonce = checkNotNull(tv.nonceOnWire)
        val oldPin = checkNotNull(tv.pinOnScreen)
        if (end == "three wrong proofs") {
            tv.confirmWrongPin().confirmWrongPin().confirmWrongPin()
        } else {
            tv.on(SessionEvent.Disconnected)
        }

        // Past the 30 s back-off that a failed window starts (docs/protocol.md §2.4 "Back-off").
        tv.connect(at = 31_000).helloUnknown(at = 31_000)
        val replayed = PairingVerifier(JcaHmacSha256()).proofFor(oldPin, oldNonce, NEW_SENDER)
        tv.on(SessionEvent.PairConfirmReceived(replayed))

        // docs/protocol.md §2.4: 3 attempts per nonce. A reconnect never continues the old
        // window; the right PIN over the old nonce is just another wrong attempt.
        assertThat(tv.nonceOnWire).isNotEqualTo(oldNonce)
        assertThat(tv.effects).containsExactly(Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = 2))
        assertThat(tv.trustStore.get(NEW_SENDER)).isNull()
    }

    private fun describe(config: StreamConfig?): String {
        val video = config!!.video
        val audio = config.audio?.let { "${it.codec} ${it.sampleRate} Hz x${it.channels}" } ?: "no audio"
        return "${video.codec} ${video.width}x${video.height}@${video.fps} ${video.bitrate} bps, $audio"
    }
}
