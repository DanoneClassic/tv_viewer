package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Adapter
import dev.tvcast.domain.support.SessionHarness.Client
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.ValueSource

/**
 * receiver_session.feature, reconnect grace: a sender that connects while another is active waits
 * up to [ReceiverSession.RECONNECT_GRACE_MILLIS] for it to leave. These cover what the feature's
 * tables leave out: the wait surviving the active session's own progress, every way that session
 * can end, a failing teardown, and the receiver stopping.
 */
class ReceiverSessionReconnectGraceTest {

    private val tv = SessionHarness()

    @Test
    fun `the grace is half a second`() {
        assertThat(ReceiverSession.RECONNECT_GRACE_MILLIS).isEqualTo(500L)
    }

    @ParameterizedTest
    @ValueSource(strings = ["handshaking", "showingPin", "connected", "streaming"])
    fun `a second sender is held, not refused, in every active state`(state: String) {
        tv.toState(state, at = 0)
        val before = tv.state

        tv.knock("B", at = 100)

        assertThat(tv.effects).containsExactly(Effect.ParkSecondClient)
        assertThat(tv.state.parkedSince).isEqualTo(100)
        assertThat(tv.state.withParked(null)).isEqualTo(before)
    }

    @Test
    fun `a sender that knocks while the receiver is idle changes nothing`() {
        tv.knock("B", at = 100)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).isEmpty()
    }

    @ParameterizedTest(name = "{0}")
    @CsvSource(
        "HELLO known,     connected",
        "HELLO unknown,   showingPin",
        "correct PIN,     connected",
        "STREAM_START,    streaming",
        "STREAM_STOP,     connected",
    )
    fun `the waiting sender keeps waiting while the active session moves on`(step: String, expected: String) {
        val start = mapOf(
            "HELLO known" to "handshaking",
            "HELLO unknown" to "handshaking",
            "correct PIN" to "showingPin",
            "STREAM_START" to "connected",
            "STREAM_STOP" to "streaming",
        ).getValue(step)
        tv.toState(start, at = 0).knock("B", at = 100)

        when (step) {
            "HELLO known" -> tv.helloKnown(at = 200)
            "HELLO unknown" -> tv.helloUnknown(at = 200)
            "correct PIN" -> tv.confirmCorrectPin(at = 200)
            "STREAM_START" -> tv.startStream(at = 200)
            else -> tv.on(SessionEvent.StreamStopReceived, at = 200)
        }

        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(expected)
        assertThat(tv.state.parkedSince).isEqualTo(100)
        tv.tick(at = 601)
        assertThat(tv.clients["B"]).isEqualTo(Client.BUSY)
    }

    @ParameterizedTest(name = "BYE in {0} -> {1}")
    @CsvSource(
        "handshaking, CloseConnection",
        "showingPin,  HidePin CloseConnection",
        "connected,   CloseConnection",
        "streaming,   StopMedia CloseConnection",
    )
    fun `a BYE from the active sender closes it and then lets the waiting sender in`(state: String, ending: String) {
        tv.toState(state, at = 0).knock("B", at = 100)

        tv.bye(ByeReason.USER, at = 300)

        assertThat(tv.effects).containsExactlyElementsOf(named(ending) + Effect.AdmitParkedClient)
        assertThat(tv.state).isEqualTo(SessionState.Handshaking(since = 300))
    }

    @ParameterizedTest(name = "connection lost in {0}")
    @CsvSource(
        "handshaking, ''",
        "showingPin,  HidePin",
        "connected,   ''",
        "streaming,   StopMedia",
    )
    fun `a dropped active connection lets the waiting sender in`(state: String, ending: String) {
        tv.toState(state, at = 0).knock("B", at = 100)

        tv.on(SessionEvent.Disconnected, at = 300)

        assertThat(tv.effects).containsExactlyElementsOf(named(ending) + Effect.AdmitParkedClient)
        assertThat(tv.state).isEqualTo(SessionState.Handshaking(since = 300))
    }

    @ParameterizedTest(name = "{0}")
    @ValueSource(strings = ["version mismatch", "pairing failed", "protocol error", "handshake timeout"])
    fun `however the active session ends, the waiting sender is let in`(ending: String) {
        when (ending) {
            "version mismatch" -> tv.toHandshaking(at = 0).knock("B", at = 100)
                .hello(SessionHarness.KNOWN_SENDER, SessionHarness.KNOWN_TOKEN, version = 2, at = 200)
            "pairing failed" -> tv.toShowingPin(at = 0).knock("B", at = 100)
                .also { repeat(3) { tv.confirmWrongPin(at = 200) } }
            "protocol error" -> tv.toStreaming(at = 0).knock("B", at = 100)
                .on(SessionEvent.ProtocolErrorReceived, at = 200)
            else -> tv.toHandshaking(at = 0).knock("B", at = 4_900).tick(at = 5_001)
        }

        assertThat(tv.clients["B"]).isEqualTo(Client.LET_IN)
        assertThat(tv.effects.last()).isEqualTo(Effect.AdmitParkedClient)
        assertThat(tv.effects).contains(Effect.CloseConnection)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("handshaking")
    }

    @Test
    fun `the sender let in has its own 5 s handshake deadline from the moment it is let in`() {
        tv.toConnected(at = 0).knock("B", at = 100).bye(at = 300)

        tv.tick(at = 5_300)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo("handshaking")
        tv.tick(at = 5_301)
        assertThat(tv.state).isEqualTo(SessionState.Advertising)
    }

    @Test
    fun `the sender let in no longer counts as waiting, so the next one waits again`() {
        tv.toConnected(at = 0).knock("B", at = 100).bye(at = 300)
        assertThat(tv.state.parkedSince).isNull()

        tv.knock("C", at = 400)

        assertThat(tv.clients["C"]).isEqualTo(Client.WAITING)
    }

    @Test
    fun `after a waiting sender was turned away the next one may wait again`() {
        tv.toConnected(at = 0).knock("B", at = 0).tick(at = 501)
        assertThat(tv.state.parkedSince).isNull()

        tv.knock("C", at = 600)

        assertThat(tv.clients["C"]).isEqualTo(Client.WAITING)
    }

    @Test
    fun `turning a waiting sender away leaves the active session as it was`() {
        tv.toConnected(at = 0).knock("B", at = 0)

        tv.tick(at = 501)

        assertThat(tv.effects).containsExactly(Effect.RejectParkedClient)
        assertThat(tv.state).isEqualTo(SessionState.Connected(SessionHarness.KNOWN_SENDER, lastFrameAt = 0, lastPingSentAt = 0))
    }

    @Test
    fun `only a tick turns a waiting sender away, not a late frame from the active sender`() {
        tv.toConnected(at = 0).knock("B", at = 0)

        tv.on(SessionEvent.PingReceived(9), at = 900)

        assertThat(tv.effects).containsExactly(Effect.SendPong(9))
        assertThat(tv.clients["B"]).isEqualTo(Client.WAITING)
    }

    @Test
    fun `the active sender still gets its PING while a sender waits`() {
        tv.toStreaming(at = 0).knock("B", at = 700)

        tv.tick(at = 1_000)

        assertThat(tv.effects).containsExactly(Effect.SendPing(t = 1_000), Effect.SendReceiverReport)
        assertThat(tv.clients["B"]).isEqualTo(Client.WAITING)
    }

    @Test
    fun `a tick that drops a silent active sender lets the waiting sender in even after the grace`() {
        tv.toConnected(at = 0).knock("B", at = 2_000)

        tv.tick(at = 3_001)

        assertThat(tv.effects).containsExactly(Effect.CloseConnection, Effect.AdmitParkedClient)
        assertThat(tv.clients["B"]).isEqualTo(Client.LET_IN)
    }

    /**
     * The stop of the media pipeline is cut short by its failure, so the batch that would have let
     * B in never finished. The old connection is still the current one: it is closed now (with the
     * protocol_error a live session gets for a failing adapter) and B is still let in.
     */
    @Test
    fun `a media pipeline that fails to stop as the session ends still lets the waiting sender in`() {
        val tv = SessionHarness(failing = setOf(Adapter.MEDIA_STOP)).toStreaming(at = 0).knock("B", at = 100)

        tv.bye(at = 300)

        assertThat(tv.effects).containsExactly(
            Effect.StopMedia,
            Effect.SendBye(ByeReason.PROTOCOL_ERROR),
            Effect.CloseConnection,
            Effect.AdmitParkedClient,
        )
        assertThat(tv.clients["B"]).isEqualTo(Client.LET_IN)
        assertThat(tv.state).isEqualTo(SessionState.Handshaking(since = 300))
    }

    @ParameterizedTest(name = "stop in {0} -> {1}")
    @CsvSource(
        "handshaking, ''",
        "showingPin,  HidePin",
        "connected,   ''",
        "streaming,   StopMedia",
    )
    fun `stopping the receiver undoes the session, says goodbye and hangs up on the waiting sender`(state: String, teardown: String) {
        tv.toState(state, at = 0).knock("B", at = 100)

        tv.stop(at = 200)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(named(teardown) + goodbye + Effect.DropParkedClient)
    }

    /** docs/architecture.md "Resilience (T7.3)": the active sender hears BYE user, so it stops at once. */
    @ParameterizedTest(name = "stop in {0} -> {1}")
    @CsvSource(
        "handshaking, ''",
        "showingPin,  HidePin",
        "connected,   ''",
        "streaming,   StopMedia",
    )
    fun `stopping the receiver with nobody waiting undoes the session and says goodbye`(state: String, teardown: String) {
        tv.toState(state, at = 0)

        tv.stop(at = 200)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(named(teardown) + goodbye)
    }

    private val goodbye = listOf(Effect.SendBye(ByeReason.USER), Effect.CloseConnection)

    private fun named(effects: String): List<Effect> = effects.split(' ').filter { it.isNotEmpty() }.map {
        when (it) {
            "HidePin" -> Effect.HidePin
            "StopMedia" -> Effect.StopMedia
            "CloseConnection" -> Effect.CloseConnection
            else -> error("unknown effect $it")
        }
    }
}
