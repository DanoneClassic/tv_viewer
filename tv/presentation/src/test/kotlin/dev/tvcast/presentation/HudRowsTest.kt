package dev.tvcast.presentation

import dev.tvcast.domain.StreamMetrics
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** The HUD's rows (docs/protocol.md §4.10): what is measured, and how each number is written. */
class HudRowsTest {
    private val metrics = StreamMetrics(
        rttMs = 4,
        decodeMs = 6,
        jitterMs = 2,
        fps = 59.94,
        bitrateMbps = 11.84,
        lossPercent = 0.26,
        frameAgeMs = 8,
        stalls = 2,
        maxFrameGapMs = 184,
    )

    private fun rows(m: StreamMetrics = metrics, separator: Char = '.') = hudRows(m, separator).associate { it.label to it.value }

    @Test
    fun `the HUD lists round trip, decode time, jitter, fps, bitrate, loss, frame age, stalls and the longest gap, in that order`() {
        assertThat(hudRows(metrics, '.').map { it.label }).containsExactly(
            HudLabel.RTT,
            HudLabel.DECODE,
            HudLabel.JITTER,
            HudLabel.FPS,
            HudLabel.BITRATE,
            HudLabel.LOSS,
            HudLabel.FRAME_AGE,
            HudLabel.STALLS,
            HudLabel.MAX_GAP,
        )
    }

    @Test
    fun `stalls are a whole count and the longest gap whole milliseconds`() {
        assertThat(rows()).containsEntry(HudLabel.STALLS, "2").containsEntry(HudLabel.MAX_GAP, "184")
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
    fun `the decimal separator is the one given`() {
        assertThat(rows(separator = ',')).containsEntry(HudLabel.FPS, "59,9").containsEntry(HudLabel.LOSS, "0,3")
    }

    @Test
    fun `decimals are rounded to the nearest tenth and keep a zero tenth`() {
        val m = metrics.copy(fps = 60.0, bitrateMbps = 9.96, lossPercent = 12.04)

        assertThat(rows(m)).containsEntry(HudLabel.FPS, "60.0")
            .containsEntry(HudLabel.BITRATE, "10.0")
            .containsEntry(HudLabel.LOSS, "12.0")
    }

    @Test
    fun `a round trip and frame age that are not known yet show a dash`() {
        val unknown = metrics.copy(rttMs = null, frameAgeMs = null)

        assertThat(rows(unknown)).containsEntry(HudLabel.RTT, "–").containsEntry(HudLabel.FRAME_AGE, "–")
    }
}
