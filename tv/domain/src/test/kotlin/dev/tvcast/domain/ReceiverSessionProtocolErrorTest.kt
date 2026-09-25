package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * docs/protocol.md §2.1: a frame the peer got wrong (oversize, not JSON, missing required
 * fields) is a protocol error, and the receiver closes with BYE protocol_error.
 */
class ReceiverSessionProtocolErrorTest {

    private val tv = SessionHarness()

    @ParameterizedTest(name = "protocol error in {0} -> {1}")
    @CsvSource(
        "handshaking, ''",
        "showingPin,  HidePin",
        "connected,   ''",
        "streaming,   StopMedia",
    )
    fun `a malformed frame tears down the session, says BYE protocol_error and closes`(state: String, teardown: String) {
        tv.toState(state).on(SessionEvent.ProtocolErrorReceived)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(
            named(teardown) + Effect.SendBye(ByeReason.PROTOCOL_ERROR) + Effect.CloseConnection,
        )
    }

    @Test
    fun `a protocol error while advertising has no session to end`() {
        tv.on(SessionEvent.ProtocolErrorReceived)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).isEmpty()
    }

    @ParameterizedTest(name = "unknown type in {0} -> {1}")
    @CsvSource("handshaking, ''", "showingPin, HidePin")
    fun `an unknown message type inside the handshake is a protocol error`(state: String, teardown: String) {
        tv.toState(state).on(SessionEvent.UnknownMessageReceived(typeCode = 0x55))

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactlyElementsOf(
            named(teardown) + Effect.SendBye(ByeReason.PROTOCOL_ERROR) + Effect.CloseConnection,
        )
    }

    @ParameterizedTest(name = "unknown type in {0} is ignored")
    @CsvSource("connected", "streaming")
    fun `an unknown message type after the handshake is ignored but proves the sender is alive`(state: String) {
        tv.toState(state, at = 0).on(SessionEvent.UnknownMessageReceived(typeCode = 0x55), at = 2_500)

        assertThat(tv.effects).isEmpty()
        tv.tick(at = 5_500)
        assertThat(SessionHarness.nameOf(tv.state)).isEqualTo(state)
    }

    private fun named(effects: String): List<Effect> = effects.split(' ').filter { it.isNotEmpty() }.map {
        when (it) {
            "HidePin" -> Effect.HidePin
            "StopMedia" -> Effect.StopMedia
            else -> error("unknown effect $it")
        }
    }
}
