package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** What the receive path measures for the debug HUD and RECEIVER_REPORT (docs/protocol.md §4.8, §4.10). */
class VideoReceivePathMeasurementsTest {
    private val timings = RenderTimings()
    private val path = VideoReceivePath(VideoFrameSink { true }, timings = timings)

    private fun video(sequence: Int, frameId: Long = sequence.toLong(), payload: Int = 10) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, frameId == 0L, frameId == 0L, sequence, frameId, frameId * 900, 0, 1),
        ByteArray(payload),
    ).encode()

    private fun audio() = MediaPacket(
        MediaPacketHeader(Stream.AUDIO, false, false, 0, 0, 0, 0, 1),
        ByteArray(960),
    ).encode()

    @Test
    fun `nothing received measures nothing`() {
        assertThat(path.takeMeasurements(nowMs = 0)).isEqualTo(VideoMeasurements(0, 0, 0, 0, 0))
    }

    @Test
    fun `received bytes count the video datagrams, headers included, but not audio or junk`() {
        val first = video(0)
        path.onDatagram(first, nowMs = 0)
        path.onDatagram(audio(), nowMs = 0)
        path.onDatagram(ByteArray(5), nowMs = 0)
        path.onDatagram(video(1, payload = 100), nowMs = 0)

        assertThat(path.takeMeasurements(nowMs = 1_000).bytes).isEqualTo(first.size + (first.size + 90).toLong())
    }

    @Test
    fun `the first window starts at the first video datagram`() {
        path.onDatagram(audio(), nowMs = 100)
        path.onDatagram(video(0), nowMs = 400)

        assertThat(path.takeMeasurements(nowMs = 1_400).windowMs).isEqualTo(1_000)
    }

    @Test
    fun `each later window starts when the previous report was taken`() {
        path.onDatagram(video(0), nowMs = 400)
        path.takeMeasurements(nowMs = 1_400)

        assertThat(path.takeMeasurements(nowMs = 2_450).windowMs).isEqualTo(1_050)
    }

    @Test
    fun `bytes start from zero after a report`() {
        path.onDatagram(video(0), nowMs = 0)
        path.takeMeasurements(nowMs = 1_000)
        path.onDatagram(video(1), nowMs = 1_100)

        assertThat(path.takeMeasurements(nowMs = 2_000).bytes).isEqualTo(video(1).size.toLong())
    }

    @Test
    fun `rendered frames and decodeMs come from the decoder's own reports`() {
        path.onDatagram(video(0), nowMs = 0)
        timings.onQueued(presentationTimeUs = 1, arrivedAtMs = 0)
        timings.onRendered(presentationTimeUs = 1, nowMs = 9)

        val measured = path.takeMeasurements(nowMs = 1_000)

        assertThat(measured.renderedFrames).isEqualTo(1)
        assertThat(measured.decodeMs).isEqualTo(9)
    }

    @Test
    fun `without a time the window ends at the last datagram`() {
        path.onDatagram(video(0), nowMs = 400)
        path.onDatagram(video(1), nowMs = 900)

        assertThat(path.takeMeasurements().windowMs).isEqualTo(500)
    }

    /** T8.5: a hitch in the picture is a frame that completed more than 100 ms after the one before it. */
    @Test
    fun `frames completing more than 100 ms apart are counted as stalls, with the longest gap`() {
        path.onDatagram(video(0), nowMs = 0)
        path.onDatagram(video(1), nowMs = 16)
        path.onDatagram(video(2), nowMs = 200)
        path.onDatagram(video(3), nowMs = 216)

        val measured = path.takeMeasurements(nowMs = 1_000)

        assertThat(measured.stalls).isEqualTo(1)
        assertThat(measured.maxFrameGapMs).isEqualTo(184)
    }

    @Test
    fun `stalls start from zero after a report`() {
        path.onDatagram(video(0), nowMs = 0)
        path.onDatagram(video(1), nowMs = 300)
        path.takeMeasurements(nowMs = 1_000)
        path.onDatagram(video(2), nowMs = 316)

        val measured = path.takeMeasurements(nowMs = 2_000)

        assertThat(measured.stalls).isEqualTo(0)
        assertThat(measured.maxFrameGapMs).isEqualTo(16)
    }
}
