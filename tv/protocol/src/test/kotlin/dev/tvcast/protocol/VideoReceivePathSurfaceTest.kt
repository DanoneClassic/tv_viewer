package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** docs/protocol.md §4.9 where a feature row cannot reach: the surface going away while a frame is being offered. */
class VideoReceivePathSurfaceTest {

    private var surface = true

    private val vanishingSink = object : VideoFrameSink {
        override val canRender: Boolean get() = surface

        override fun offer(frame: ReassembledFrame): Boolean {
            surface = false
            return false
        }
    }

    private fun keyframe(sequence: Int) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, true, true, sequence, sequence.toLong(), 0, 0, 1),
        byteArrayOf(1),
    ).encode()

    @Test
    fun `a frame declined because the surface just went away is not a loss`() {
        val path = VideoReceivePath(vanishingSink)

        assertThat(path.onDatagram(keyframe(0), nowMs = 0)).isFalse()
    }

    @Test
    fun `a frame declined with the surface still there is a loss`() {
        val path = VideoReceivePath(VideoFrameSink { false })

        assertThat(path.onDatagram(keyframe(0), nowMs = 0)).isTrue()
    }
}
