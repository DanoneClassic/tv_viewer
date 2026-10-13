package dev.tvcast.presentation

import dev.tvcast.domain.StreamMetrics
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.util.Locale

/** The HUD's rows (docs/protocol.md §4.10): what is measured, and how each number is written for the person's locale. */
class HudRowsTest {
    private val metrics = StreamMetrics(
        rttMs = 4,
        decodeMs = 6,
        jitterMs = 2,
        fps = 59.94,
        bitrateMbps = 11.84,
        lossPercent = 0.26,
        frameAgeMs = 8,
    )

    private fun rows(m: StreamMetrics = metrics, locale: Locale = Locale.US) = hudRows(m, locale).associate { it.label to it.value }

    @Test
    fun `the HUD lists round trip, decode time, jitter, fps, bitrate, loss and frame age, in that order`() {
        assertThat(hudRows(metrics, Locale.US).map { it.label }).containsExactly(
            HudLabel.RTT,
            HudLabel.DECODE,
            HudLabel.JITTER,
            HudLabel.FPS,
            HudLabel.BITRATE,
            HudLabel.LOSS,
            HudLabel.FRAME_AGE,
        )
    }

    @Test
    fun `milliseconds are whole numbers`() {
        assertThat(rows()).containsEntry(HudLabel.RTT, "4")
            .containsEntry(HudLabel.DECODE, "6")
            .containsEntry(HudLabel.JITTER, "2")
            .containsEntry(HudLabel.FRAME_AGE, "8")
    }

    @Test
    fun `fps, bitrate and loss have one decimal`() {
        assertThat(rows()).containsEntry(HudLabel.FPS, "59.9")
            .containsEntry(HudLabel.BITRATE, "11.8")
            .containsEntry(HudLabel.LOSS, "0.3")
    }

    @Test
    fun `decimals follow the locale`() {
        assertThat(rows(locale = Locale("ru", "RU"))).containsEntry(HudLabel.FPS, "59,9")
    }

    @Test
    fun `a round trip and frame age that are not known yet show a dash`() {
        val unknown = metrics.copy(rttMs = null, frameAgeMs = null)

        assertThat(rows(unknown)).containsEntry(HudLabel.RTT, "–").containsEntry(HudLabel.FRAME_AGE, "–")
    }
}
