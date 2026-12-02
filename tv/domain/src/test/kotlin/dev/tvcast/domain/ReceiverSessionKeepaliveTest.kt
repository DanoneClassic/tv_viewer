package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.ValueSource

/** docs/protocol.md §2.3 "Keepalive": each side sends PING every 1 s; PING is answered with PONG. */
class ReceiverSessionKeepaliveTest {

    private val tv = SessionHarness()

    @ParameterizedTest(name = "{0}, tick at {1} -> ping {2}")
    @CsvSource(
        "connected, 999,  false",
        "connected, 1000, true",
        "connected, 1001, true",
        "streaming, 999,  false",
        "streaming, 1000, true",
        "streaming, 1001, true",
    )
    fun `the receiver pings once a second while a sender is connected`(state: String, now: Long, pings: Boolean) {
        tv.toState(state, at = 0).tick(now)

        assertThat(tv.effects.filterIsInstance<Effect.SendPing>())
            .isEqualTo(if (pings) listOf(Effect.SendPing(t = now)) else emptyList<Effect>())
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
    }

    @Test
    fun `the next ping is due one second after the previous ping was sent`() {
        tv.toConnected(at = 0).tick(1_000)

        tv.tick(1_999)
        assertThat(tv.effects).isEmpty()

        tv.tick(2_000)
        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 2_000))
        assertThat(tv.keepaliveSent).containsExactly("PING 1000", "PING 2000")
    }

    @Test
    fun `a late tick pings once and the schedule restarts from that ping`() {
        tv.toConnected(at = 0).on(SessionEvent.FrameReceived, at = 2_000).tick(2_500)
        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 2_500))

        tv.tick(3_499)
        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `frames received from the sender do not delay the receiver's own ping`() {
        tv.toConnected(at = 0).on(SessionEvent.FrameReceived, at = 900).tick(1_000)

        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 1_000))
    }

    @Test
    fun `starting the stream keeps the ping schedule`() {
        tv.toConnected(at = 0).tick(1_000).startStream(at = 1_500)

        tv.tick(1_999)
        assertThat(tv.effects).isEmpty()
        tv.tick(2_000)
        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 2_000))
    }

    @Test
    fun `stopping the stream keeps the ping schedule`() {
        tv.toStreaming(at = 0).tick(1_000).on(SessionEvent.StreamStopReceived, at = 1_500)

        tv.tick(1_999)
        assertThat(tv.effects).isEmpty()
        tv.tick(2_000)
        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 2_000))
    }

    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin"])
    fun `no pings before the sender is connected`(state: String) {
        tv.toState(state, at = 0).tick(1_000)

        assertThat(tv.effects).isEmpty()
    }

    @Test
    fun `when the peer is gone the receiver closes instead of pinging`() {
        tv.toConnected(at = 0).tick(3_001)

        assertThat(tv.effects).containsExactly(Effect.CloseConnection)
    }

    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin", "connected", "streaming"])
    fun `a PING is answered with a PONG echoing its t and the state is kept`(state: String) {
        tv.toState(state, at = 0).on(SessionEvent.PingReceived(t = 987_654_321L), at = 500)

        assertThat(tv.effects).containsExactly(Effect.SendPong(t = 987_654_321L))
        assertThat(tv.keepaliveSent).containsExactly("PONG 987654321")
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
    }

    @Test
    fun `PINGs before HELLO are answered but do not extend the 5 s handshake deadline`() {
        // docs/protocol.md §2.3: 5 s without HELLO closes, whatever else the peer sends.
        tv.toHandshaking(at = 0)
            .on(SessionEvent.PingReceived(t = 1), at = 2_000)
            .on(SessionEvent.PingReceived(t = 2), at = 4_500)
            .tick(5_001)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(Effect.CloseConnection)
        assertThat(tv.keepaliveSent).containsExactly("PONG 1", "PONG 2")
    }

    @Test
    fun `a PING keeps the session alive for another 3 s`() {
        tv.toConnected(at = 0).on(SessionEvent.PingReceived(t = 7), at = 2_500)

        tv.tick(5_500)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("connected")
        tv.tick(5_501)
        assertThat(tv.state).isEqualTo(SessionState.Advertising)
    }
}
