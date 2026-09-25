package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Adapter
import dev.tvcast.domain.support.SessionHarness.Companion.CONFIG
import dev.tvcast.domain.support.SessionHarness.Companion.NEW_SENDER
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.ValueSource

/**
 * One of the receiver's own adapters (media, trust store) failed. The protocol has no "internal
 * error" reason, so a live session ends with the closest one, BYE protocol_error; a session that
 * is already over only makes sure its connection is closed.
 */
class ReceiverSessionAdapterFailureTest {

    private val bye = listOf(Effect.SendBye(ByeReason.PROTOCOL_ERROR), Effect.CloseConnection)

    @Test
    fun `a media receiver that fails to start ends the session instead of announcing a port`() {
        val tv = SessionHarness(failing = setOf(Adapter.MEDIA_START)).toConnected()

        tv.startStream()

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        // The half-started pipeline is still asked to stop, to release whatever it holds.
        assertThat(tv.effects).containsExactlyElementsOf(listOf(Effect.StartMedia(CONFIG), Effect.StopMedia) + bye)
    }

    @Test
    fun `a trust store that fails to save ends pairing before the sender is given a token`() {
        val tv = SessionHarness(failing = setOf(Adapter.TRUST_STORE)).toShowingPin()

        tv.confirmCorrectPin()

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        val stored = tv.effects.filterIsInstance<Effect.StoreTrust>().single()
        assertThat(tv.effects).containsExactlyElementsOf(listOf(Effect.HidePin, stored) + bye)
        assertThat(tv.trustStore.get(NEW_SENDER)).isNull()
    }

    @Test
    fun `a media receiver that fails to stop on STREAM_STOP ends the session`() {
        val tv = SessionHarness(failing = setOf(Adapter.MEDIA_STOP)).toStreaming()

        tv.on(SessionEvent.StreamStopReceived)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(listOf(Effect.StopMedia) + bye)
    }

    @ParameterizedTest(name = "{0}")
    @ValueSource(strings = ["bye", "disconnected", "heartbeat timeout"])
    fun `a media receiver that fails to stop after the session ended still leaves the connection closed`(end: String) {
        val tv = SessionHarness(failing = setOf(Adapter.MEDIA_STOP)).toStreaming(at = 0)

        when (end) {
            "bye" -> tv.bye()
            "disconnected" -> tv.on(SessionEvent.Disconnected)
            else -> tv.tick(at = 3_001)
        }

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(Effect.StopMedia, Effect.CloseConnection)
    }

    @ParameterizedTest(name = "{1} in {0}")
    @CsvSource(
        "handshaking, MediaStartFailed, ''",
        "showingPin,  TrustStoreFailed, HidePin",
        "connected,   TrustStoreFailed, ''",
        "connected,   MediaStopFailed,  ''",
        "streaming,   MediaStartFailed, StopMedia",
        "streaming,   MediaStopFailed,  StopMedia",
    )
    fun `an adapter failure in a live session tears it down with BYE protocol_error`(
        state: String,
        failure: String,
        teardown: String,
    ) {
        val tv = SessionHarness().toState(state)

        tv.on(failureNamed(failure))

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        val undo = if (teardown.isEmpty()) emptyList() else listOf(if (teardown == "HidePin") Effect.HidePin else Effect.StopMedia)
        assertThat(tv.effects).containsExactlyElementsOf(undo + bye)
    }

    @ParameterizedTest
    @ValueSource(strings = ["MediaStartFailed", "MediaStopFailed", "TrustStoreFailed"])
    fun `an adapter failure while advertising only closes what is left of the connection`(failure: String) {
        val tv = SessionHarness()

        tv.on(failureNamed(failure))

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(Effect.CloseConnection)
    }

    private fun failureNamed(name: String): SessionEvent = when (name) {
        "MediaStartFailed" -> SessionEvent.MediaStartFailed
        "MediaStopFailed" -> SessionEvent.MediaStopFailed
        "TrustStoreFailed" -> SessionEvent.TrustStoreFailed
        else -> error("unknown failure $name")
    }
}
