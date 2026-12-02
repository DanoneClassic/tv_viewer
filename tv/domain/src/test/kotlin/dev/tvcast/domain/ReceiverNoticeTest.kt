package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Companion.KNOWN_SENDER
import dev.tvcast.domain.support.SessionHarness.Companion.KNOWN_TOKEN
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.EnumSource

/** What the receiver tells the person at the TV when a session ends badly (the error screens). */
class ReceiverNoticeTest {
    private val tv = SessionHarness()

    @Test
    fun `a third wrong code is a pairing failure that locks for 30 seconds`() {
        tv.toShowingPin(at = 0).confirmWrongPin(at = 100).confirmWrongPin(at = 200)
        assertThat(tv.notice).isNull()

        tv.confirmWrongPin(at = 300)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.PairingFailed(retryAfterMs = 30_000))
    }

    @Test
    fun `an unknown sender knocking while locked is told how long is left`() {
        tv.toShowingPin(at = 0).confirmWrongPin().confirmWrongPin().confirmWrongPin(at = 1_000)

        tv.connect(at = 11_000).helloUnknown(at = 11_000)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.PairingFailed(retryAfterMs = 20_000))
    }

    @Test
    fun `a protocol version mismatch is a notice of its own`() {
        tv.toHandshaking().hello(KNOWN_SENDER, KNOWN_TOKEN, version = 2)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.VersionMismatch)
    }

    @Test
    fun `a second sender turned away after the grace is a busy notice`() {
        tv.toConnected(at = 0).knock("Other Mac", at = 10)
        assertThat(tv.notice).isNull()

        tv.tick(at = ReceiverSession.RECONNECT_GRACE_MILLIS + 11)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.Busy)
    }

    @Test
    fun `a third sender is turned away at once as busy`() {
        tv.toConnected(at = 0).knock("Second", at = 10).knock("Third", at = 20)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.Busy)
    }

    @Test
    fun `a stream that goes silent is a lost connection`() {
        tv.toStreaming(at = 0).tick(at = 3_001)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.ConnectionLost)
    }

    @Test
    fun `a sender that vanishes while connected is a lost connection`() {
        tv.toConnected(at = 0).on(SessionEvent.Disconnected)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.ConnectionLost)
    }

    @Test
    fun `a stream broken by a protocol error is a lost connection`() {
        tv.toStreaming(at = 0).on(SessionEvent.ProtocolErrorReceived)

        assertThat(tv.notice).isEqualTo(ReceiverNotice.ConnectionLost)
    }

    @ParameterizedTest
    @EnumSource(ByeReason::class)
    fun `a sender that says goodbye is not a lost connection`(reason: ByeReason) {
        tv.toStreaming(at = 0).bye(reason)

        assertThat(tv.notice).isNull()
    }

    @Test
    fun `the user giving up on pairing is not an error`() {
        tv.toShowingPin(at = 0).on(SessionEvent.Disconnected)

        assertThat(tv.notice).isNull()
    }

    @Test
    fun `stopping the receiver is not an error`() {
        tv.toStreaming(at = 0).stop()

        assertThat(tv.notice).isNull()
    }

    @Test
    fun `a stream that stops by request is not an error`() {
        tv.toStreaming(at = 0).on(SessionEvent.StreamStopReceived)

        assertThat(tv.notice).isNull()
    }

    @Test
    fun `a sender waiting in the grace takes over silently when the first leaves`() {
        tv.toStreaming(at = 0).knock("Other Mac", at = 10).bye(ByeReason.USER, at = 20)

        assertThat(tv.notice).isNull()
    }
}
