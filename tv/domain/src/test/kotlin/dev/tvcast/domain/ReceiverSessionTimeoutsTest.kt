package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * docs/protocol.md §2.3: heartbeat 3 s, handshake 5 s, PIN wait up to 120 s.
 * All timestamps are explicit; the session never reads a clock.
 */
class ReceiverSessionTimeoutsTest {

    private val tv = SessionHarness()

    @ParameterizedTest(name = "connected, last frame at 1000, tick at {0} -> {1}")
    @CsvSource("3999, connected", "4000, connected", "4001, advertising")
    fun `connected sender that goes silent for more than 3 s is dropped`(now: Long, expected: String) {
        tv.toConnected(at = 1_000).tick(now)

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(expected)
    }

    @Test
    fun `heartbeat timeout while connected closes the connection`() {
        tv.toConnected(at = 0).tick(3_001)

        assertThat(tv.effects).containsExactly(Effect.CloseConnection)
    }

    @Test
    fun `heartbeat timeout while streaming stops media and closes the connection`() {
        tv.toStreaming(at = 0).tick(3_001)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(Effect.StopMedia, Effect.CloseConnection)
    }

    @Test
    fun `a tick within the heartbeat window keeps the session and only pings and reports`() {
        tv.toStreaming(at = 0)

        tv.tick(3_000)

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("streaming")
        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 3_000), Effect.SendReceiverReport)
    }

    @ParameterizedTest(name = "{0}")
    @CsvSource("connected", "streaming")
    fun `any received frame keeps the session alive for another 3 s`(state: String) {
        tv.toState(state, at = 0).on(SessionEvent.FrameReceived, at = 2_500)

        tv.tick(5_500)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
        assertThat(tv.effects).doesNotContain(Effect.CloseConnection)

        tv.tick(5_501)
        assertThat(tv.state).isEqualTo(SessionState.Advertising)
    }

    @ParameterizedTest(name = "{0} while {1}")
    @CsvSource(
        "hello,  connected",
        "proof,  connected",
        "stop,   connected",
        "hello,  streaming",
        "proof,  streaming",
        "start,  streaming",
    )
    fun `an unexpected control message is ignored but still proves the peer is alive`(message: String, state: String) {
        tv.toState(state, at = 0)
        val event = mapOf(
            "hello" to SessionEvent.HelloReceived(1, SessionHarness.KNOWN_SENDER, "Mac", SessionHarness.KNOWN_TOKEN),
            "proof" to SessionEvent.PairConfirmReceived("proof"),
            "stop" to SessionEvent.StreamStopReceived,
            "start" to SessionEvent.StreamStartReceived(SessionHarness.CONFIG),
        ).getValue(message)

        tv.on(event, at = 2_000)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
        assertThat(tv.effects).isEmpty()

        tv.tick(5_000)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
    }

    @ParameterizedTest(name = "{0}")
    @CsvSource("connected", "streaming")
    fun `a second sender knocking does not keep the first session alive`(state: String) {
        tv.toState(state, at = 0).knock("B", at = 2_000).tick(3_001)

        // The first sender is dropped as silent; the one that knocked takes its place.
        assertThat(tv.effects).contains(Effect.CloseConnection)
        assertThat(tv.state).isEqualTo(SessionState.Handshaking(since = 3_001))
    }

    @Test
    fun `a received frame itself has no effect`() {
        tv.toStreaming(at = 0).on(SessionEvent.FrameReceived, at = 100)

        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `STREAM_STOP stops media, keeps the sender connected and counts as a frame`() {
        tv.toStreaming(at = 0).on(SessionEvent.StreamStopReceived, at = 2_000)

        assertThat(tv.state).isEqualTo(SessionState.Connected(SessionHarness.KNOWN_SENDER, lastFrameAt = 2_000, lastPingSentAt = 0))
        assertThat(tv.effects).containsExactly(Effect.StopMedia)
    }

    @Test
    fun `STREAM_START counts as a frame for the heartbeat`() {
        tv.toConnected(at = 0).startStream(at = 2_000).tick(5_000)

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("streaming")
    }

    @Test
    fun `handshake timeout closes the connection without a HELLO_ACK`() {
        tv.toHandshaking(at = 1_000).tick(6_001)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(Effect.CloseConnection)
    }

    @ParameterizedTest(name = "handshaking since 1000, tick at {0} -> {1}")
    @CsvSource("5999, handshaking", "6000, handshaking", "6001, advertising")
    fun `handshake deadline is measured from the connection`(now: Long, expected: String) {
        tv.toHandshaking(at = 1_000).tick(now)

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(expected)
    }

    @ParameterizedTest(name = "PIN shown at 1000, tick at {0} -> {1}")
    @CsvSource(
        "4001,   showingPin",  // exempt from the 3 s heartbeat
        "6001,   showingPin",  // exempt from the 5 s handshake timeout
        "120999, showingPin",
        "121000, showingPin",
        "121001, advertising",
    )
    fun `the PIN stays on screen for up to 120 s`(now: Long, expected: String) {
        tv.toShowingPin(at = 1_000).tick(now)

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(expected)
    }

    @Test
    fun `PIN wait timeout hides the PIN, says BYE timeout and closes`() {
        tv.toShowingPin(at = 0).tick(120_001)

        assertThat(tv.effects).containsExactly(Effect.HidePin, Effect.SendBye(ByeReason.TIMEOUT), Effect.CloseConnection)
    }

    @Test
    fun `a PIN tick before the deadline has no effect`() {
        tv.toShowingPin(at = 0).tick(120_000)

        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `a wrong attempt does not extend the PIN deadline`() {
        tv.toShowingPin(at = 0).confirmWrongPin(at = 100_000).tick(120_001)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
    }

    @Test
    fun `after pairing the heartbeat counts from the successful proof`() {
        tv.toShowingPin(at = 0).confirmCorrectPin(at = 60_000)

        tv.tick(63_000)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("connected")
        tv.tick(63_001)
        assertThat(tv.state).isEqualTo(SessionState.Advertising)
    }
}
