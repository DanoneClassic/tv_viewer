package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** docs/protocol.md §4.8: a frame the decoder declines is a late frame for the sender's bitrate control. */
class VideoReceivePathDeclinedFramesTest {

    private var surface = true

    private fun sink(accepts: Boolean) = object : VideoFrameSink {
        override val canRender: Boolean get() = surface
        override fun offer(frame: ReassembledFrame): Boolean = accepts
    }

    private fun keyframe(sequence: Int) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, true, true, sequence, sequence.toLong(), 0, 0, 1),
        byteArrayOf(1),
    ).encode()

    @Test
    fun `a frame the decoder declines is reported as a late frame`() {
        val path = VideoReceivePath(sink(accepts = false))

        path.onDatagram(keyframe(0), nowMs = 0)

        assertThat(path.takeReport().lateFrames).isEqualTo(1)
    }

    @Test
    fun `declined frames are reported once and the next report starts from zero`() {
        val path = VideoReceivePath(sink(accepts = false))
        path.onDatagram(keyframe(0), nowMs = 0)
        path.takeReport()

        assertThat(path.takeReport().lateFrames).isEqualTo(0)
    }

    @Test
    fun `a frame the decoder takes is not a late frame`() {
        val path = VideoReceivePath(sink(accepts = true))

        path.onDatagram(keyframe(0), nowMs = 0)

        assertThat(path.takeReport().lateFrames).isEqualTo(0)
    }

    @Test
    fun `a frame declined while there is no surface is not a late frame`() {
        surface = false
        val path = VideoReceivePath(sink(accepts = false))

        path.onDatagram(keyframe(0), nowMs = 0)

        assertThat(path.takeReport().lateFrames).isEqualTo(0)
    }

    @Test
    fun `a frame declined because the surface just went away is not a late frame`() {
        val vanishing = object : VideoFrameSink {
            override val canRender: Boolean get() = surface
            override fun offer(frame: ReassembledFrame): Boolean {
                surface = false
                return false
            }
        }
        val path = VideoReceivePath(vanishing)

        path.onDatagram(keyframe(0), nowMs = 0)

        assertThat(path.takeReport().lateFrames).isEqualTo(0)
    }

    @Test
    fun `declined frames within the keyframe request interval ask for one keyframe only`() {
        val path = VideoReceivePath(sink(accepts = false))

        val first = path.onDatagram(keyframe(0), nowMs = 0)
        val second = path.onDatagram(keyframe(1), nowMs = 10)

        assertThat(listOf(first, second)).containsExactly(true, false)
        assertThat(path.takeReport().lateFrames).isEqualTo(2)
    }
}
