package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.ValueSource

/** Ending a session: BYE, a dropped connection, and a second sender while busy. */
class ReceiverSessionLifecycleTest {

    private val tv = SessionHarness()

    @ParameterizedTest(name = "BYE in {0} -> {1}")
    @CsvSource(
        "handshaking, CloseConnection",
        "showingPin,  HidePin CloseConnection",
        "connected,   CloseConnection",
        "streaming,   StopMedia CloseConnection",
    )
    fun `BYE from the sender tears down what the state had started and closes`(state: String, effects: String) {
        tv.toState(state).bye(ByeReason.USER)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(named(effects))
    }

    @ParameterizedTest(name = "connection lost in {0} -> {1}")
    @CsvSource(
        "handshaking, ''",
        "showingPin,  HidePin",
        "connected,   ''",
        "streaming,   StopMedia",
    )
    fun `a dropped connection tears down what the state had started`(state: String, effects: String) {
        tv.toState(state).on(SessionEvent.Disconnected)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(named(effects))
    }

    /** A second sender first waits for the reconnect grace (ReceiverSessionReconnectGraceTest); a third does not. */
    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin", "connected", "streaming"])
    fun `a third sender is turned away as busy at once in every active state`(state: String) {
        tv.toState(state).knock("B")
        val before = tv.state

        tv.knock("C")

        assertThat(tv.state).isEqualTo(before)
        assertThat(tv.effects).containsExactly(Effect.RejectSecondClient)
    }

    @ParameterizedTest
    @ValueSource(strings = ["bye", "disconnected", "second", "hello", "proof", "start", "stop", "frame", "tick", "stopped", "admitted"])
    fun `while advertising nothing but a new connection has any effect`(event: String) {
        val stray = mapOf(
            "bye" to SessionEvent.ByeReceived(ByeReason.USER),
            "disconnected" to SessionEvent.Disconnected,
            "second" to SessionEvent.SecondClientConnected,
            "hello" to SessionEvent.HelloReceived(1, SessionHarness.KNOWN_SENDER, "Mac", SessionHarness.KNOWN_TOKEN),
            "proof" to SessionEvent.PairConfirmReceived("proof"),
            "start" to SessionEvent.StreamStartReceived(SessionHarness.CONFIG),
            "stop" to SessionEvent.StreamStopReceived,
            "frame" to SessionEvent.FrameReceived,
            "tick" to SessionEvent.Tick,
            "stopped" to SessionEvent.ReceiverStopped,
            "admitted" to SessionEvent.ParkedClientAdmitted,
        ).getValue(event)

        tv.on(stray, at = 999_999)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).isEmpty()
    }

    private fun named(effects: String): List<Effect> = effects.split(' ').filter { it.isNotEmpty() }.map {
        when (it) {
            "HidePin" -> Effect.HidePin
            "StopMedia" -> Effect.StopMedia
            "CloseConnection" -> Effect.CloseConnection
            else -> error("unknown effect $it")
        }
    }
}
