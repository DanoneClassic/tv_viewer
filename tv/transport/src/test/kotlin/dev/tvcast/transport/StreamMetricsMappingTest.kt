package dev.tvcast.transport

import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.within
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/** What the HUD shows (docs/protocol.md §4.10), derived from one report period's counts and measurements. */
class StreamMetricsMappingTest {
    private fun report(received: Long = 100, lost: Long = 0) = VideoReport(received, lost, lateFrames = 0)

    private fun measured(
        jitterMs: Long = 0,
        decodeMs: Long = 0,
        renderedFrames: Long = 0,
        bytes: Long = 0,
        windowMs: Long = 1_000,
        stalls: Long = 0,
        maxFrameGapMs: Long = 0,
    ) = VideoMeasurements(jitterMs, decodeMs, renderedFrames, bytes, windowMs, stalls, maxFrameGapMs)

    @Test
    fun `stalls and the longest frame gap are passed on`() {
        val metrics = streamMetricsOf(report(), measured(stalls = 3, maxFrameGapMs = 240), rttMs = null)

        assertThat(metrics.stalls).isEqualTo(3)
        assertThat(metrics.maxFrameGapMs).isEqualTo(240)
    }

    @Test
    fun `jitter, decode time and the round trip are passed on`() {
        val metrics = streamMetricsOf(report(), measured(jitterMs = 7, decodeMs = 4), rttMs = 12)

        assertThat(metrics.jitterMs).isEqualTo(7)
        assertThat(metrics.decodeMs).isEqualTo(4)
        assertThat(metrics.rttMs).isEqualTo(12)
    }

    @ParameterizedTest(name = "{0} frames in {1} ms -> {2} fps")
    @CsvSource("60, 1000, 60.0", "59, 1000, 59.0", "30, 500, 60.0", "5, 2000, 2.5", "0, 1000, 0.0", "10, 0, 0.0")
    fun `rendered fps is the frames rendered over the window`(frames: Long, windowMs: Long, fps: Double) {
        assertThat(streamMetricsOf(report(), measured(renderedFrames = frames, windowMs = windowMs), rttMs = null).fps)
            .isCloseTo(fps, within(1e-9))
    }

    @ParameterizedTest(name = "{0} bytes in {1} ms -> {2} Mbit/s")
    @CsvSource("1500000, 1000, 12.0", "750000, 500, 12.0", "125000, 1000, 1.0", "0, 1000, 0.0", "5000, 0, 0.0")
    fun `received bitrate is the bits received over the window`(bytes: Long, windowMs: Long, mbps: Double) {
        assertThat(streamMetricsOf(report(), measured(bytes = bytes, windowMs = windowMs), rttMs = null).bitrateMbps)
            .isCloseTo(mbps, within(1e-9))
    }

    @ParameterizedTest(name = "{0} received, {1} lost -> {2} %")
    @CsvSource("97, 3, 3.0", "100, 0, 0.0", "0, 0, 0.0", "1, 1, 50.0", "0, 5, 100.0")
    fun `loss is the share of the packets that should have arrived`(received: Long, lost: Long, percent: Double) {
        assertThat(streamMetricsOf(report(received, lost), measured(), rttMs = null).lossPercent)
            .isCloseTo(percent, within(1e-9))
    }

    @ParameterizedTest(name = "rtt {0} ms, decode {1} ms -> {2} ms")
    @CsvSource("10, 4, 9", "5, 4, 7", "0, 3, 3", "1, 0, 1")
    fun `a frame is about half a round trip plus its receive-to-render time old when it shows`(
        rttMs: Long,
        decodeMs: Long,
        ageMs: Long,
    ) {
        assertThat(streamMetricsOf(report(), measured(decodeMs = decodeMs), rttMs).frameAgeMs).isEqualTo(ageMs)
    }

    @Test
    fun `without a round trip the frame age is unknown`() {
        val metrics = streamMetricsOf(report(), measured(decodeMs = 4), rttMs = null)

        assertThat(metrics.rttMs).isNull()
        assertThat(metrics.frameAgeMs).isNull()
    }
}
