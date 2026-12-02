package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/**
 * docs/protocol.md §4.10: the receiver's own PING carries `t = now`; the PONG that echoes it is one
 * round trip, `now - t`, smoothed into the session's RTT.
 */
class ReceiverSessionRttTest {

    private val tv = SessionHarness()

    private fun rtt(): Long? = when (val state = tv.state) {
        is SessionState.Connected -> state.rtt.smoothedMs
        is SessionState.Streaming -> state.rtt.smoothedMs
        else -> error("no live session: $state")
    }

    @ParameterizedTest
    @ValueSource(strings = ["connected", "streaming"])
    fun `the PONG of our PING is one round trip`(state: String) {
        tv.toState(state, at = 0).tick(1_000).on(SessionEvent.PongReceived(t = 1_000), at = 1_012)

        assertThat(rtt()).isEqualTo(12)
    }

    @Test
    fun `there is no round trip before the first PONG`() {
        tv.toStreaming(at = 0).tick(1_000)

        assertThat(rtt()).isNull()
    }

    @Test
    fun `round trips are smoothed`() {
        tv.toConnected(at = 0)
            .tick(1_000).on(SessionEvent.PongReceived(t = 1_000), at = 1_008)
            .tick(2_000).on(SessionEvent.PongReceived(t = 2_000), at = 2_016)

        assertThat(rtt()).isEqualTo(9)
    }

    @Test
    fun `starting and stopping the stream keep the estimate`() {
        tv.toConnected(at = 0).tick(1_000).on(SessionEvent.PongReceived(t = 1_000), at = 1_010)

        tv.startStream(at = 1_100)
        assertThat(rtt()).isEqualTo(10)

        tv.on(SessionEvent.StreamStopReceived, at = 1_200)
        assertThat(rtt()).isEqualTo(10)
    }

    @Test
    fun `a new session starts without an estimate`() {
        tv.toConnected(at = 0).tick(1_000).on(SessionEvent.PongReceived(t = 1_000), at = 1_010).bye(at = 1_100)

        tv.connect(at = 1_200).helloKnown(at = 1_200)

        assertThat(rtt()).isNull()
    }

    @Test
    fun `a PONG echoing a time in our future is not a round trip`() {
        tv.toConnected(at = 0).on(SessionEvent.PongReceived(t = 500), at = 100)

        assertThat(rtt()).isNull()
    }

    @Test
    fun `a PONG is a sign of life like any frame`() {
        tv.toConnected(at = 0).on(SessionEvent.PongReceived(t = 0), at = 2_500)

        tv.tick(5_500)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("connected")
    }

    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin"])
    fun `a PONG before the sender is connected changes nothing`(state: String) {
        val before = tv.toState(state, at = 0).state

        tv.on(SessionEvent.PongReceived(t = 0), at = 100)

        assertThat(tv.state).isEqualTo(before)
        assertThat(tv.effects).isEmpty()
    }
}
