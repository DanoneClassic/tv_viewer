package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Behaviour beyond frame_reassembly.feature: what a completed frame carries,
 * inconsistent fragments, and the loss signals the decodability gate needs.
 */
class FrameReassemblerTest {
    private val reassembler = FrameReassembler()

    private fun packet(
        frameId: Long,
        index: Int,
        count: Int,
        payload: ByteArray = byteArrayOf(index.toByte()),
        keyframe: Boolean = false,
        codecConfig: Boolean = false,
        timestamp: Long = 0,
    ) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, keyframe, codecConfig, sequence = 0, frameId, timestamp, index, count),
        payload,
    )

    @Test
    fun `a completed frame joins fragment payloads in fragmentIndex order`() {
        reassembler.accept(packet(7, index = 2, count = 3, payload = byteArrayOf(5, 6)), nowMs = 0)
        reassembler.accept(packet(7, index = 0, count = 3, payload = byteArrayOf(1, 2)), nowMs = 0)

        val frame = reassembler.accept(packet(7, index = 1, count = 3, payload = byteArrayOf(3, 4)), nowMs = 0).completed

        assertThat(frame!!.data).containsExactly(1, 2, 3, 4, 5, 6)
    }

    @Test
    fun `a completed frame keeps its header's keyframe, codec config and timestamp`() {
        val frame = reassembler.accept(
            packet(7, index = 0, count = 1, keyframe = true, codecConfig = true, timestamp = 90_000),
            nowMs = 0,
        ).completed!!

        assertThat(frame.frameId).isEqualTo(7)
        assertThat(frame.isKeyframe).isTrue()
        assertThat(frame.isCodecConfig).isTrue()
        assertThat(frame.timestamp).isEqualTo(90_000)
    }

    @Test
    fun `a completed frame carries the arrival time of its last fragment`() {
        reassembler.accept(packet(7, index = 0, count = 2), nowMs = 10)

        val frame = reassembler.accept(packet(7, index = 1, count = 2), nowMs = 25).completed!!

        assertThat(frame.arrivedAtMs).isEqualTo(25)
    }

    @Test
    fun `a P-frame is not reported as a keyframe`() {
        val frame = reassembler.accept(packet(7, index = 0, count = 1), nowMs = 0).completed!!

        assertThat(frame.isKeyframe).isFalse()
        assertThat(frame.isCodecConfig).isFalse()
    }

    @Test
    fun `a fragment disagreeing with its frame's fragmentCount is ignored`() {
        reassembler.accept(packet(7, index = 0, count = 2), nowMs = 0)

        assertThat(reassembler.accept(packet(7, index = 2, count = 3), nowMs = 0).completed).isNull()
        assertThat(reassembler.accept(packet(7, index = 1, count = 2), nowMs = 0).completed).isNotNull()
    }

    @Test
    fun `nothing completes while fragments are missing`() {
        val outcome = reassembler.accept(packet(7, index = 0, count = 2), nowMs = 0)

        assertThat(outcome.completed).isNull()
        assertThat(outcome.discardedFrameIds).isEmpty()
        assertThat(outcome.framesMissingBefore).isFalse()
        assertThat(reassembler.isPending(7)).isTrue()
    }

    @Test
    fun `a completed frame is no longer pending`() {
        reassembler.accept(packet(7, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.isPending(7)).isFalse()
    }

    @Test
    fun `frames discarded as late are reported with the frame that made them late`() {
        reassembler.accept(packet(10, index = 0, count = 2), nowMs = 0)
        reassembler.accept(packet(11, index = 0, count = 2), nowMs = 0)

        val outcome = reassembler.accept(packet(12, index = 0, count = 1), nowMs = 0)

        assertThat(outcome.discardedFrameIds).containsExactlyInAnyOrder(10, 11)
        assertThat(reassembler.lateFrames).isEqualTo(2)
        assertThat(reassembler.isPending(10)).isFalse()
    }

    @Test
    fun `a newer incomplete frame survives when an older frame completes`() {
        reassembler.accept(packet(11, index = 0, count = 2), nowMs = 0)
        reassembler.accept(packet(10, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.lateFrames).isZero()
        assertThat(reassembler.accept(packet(11, index = 1, count = 2), nowMs = 0).completed?.frameId).isEqualTo(11)
    }

    @Test
    fun `a fragment of a frame older than the last completed one is ignored`() {
        reassembler.accept(packet(10, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.accept(packet(9, index = 0, count = 1), nowMs = 0).completed).isNull()
        assertThat(reassembler.isPending(9)).isFalse()
    }

    @Test
    fun `completing a frame right after the previous one reports no missing frames`() {
        reassembler.accept(packet(10, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.accept(packet(11, index = 0, count = 1), nowMs = 0).framesMissingBefore).isFalse()
    }

    @Test
    fun `completing a frame after a skipped frameId reports missing frames`() {
        reassembler.accept(packet(10, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.accept(packet(12, index = 0, count = 1), nowMs = 0).framesMissingBefore).isTrue()
    }

    @Test
    fun `the frameId after 2^32 - 1 is the next frame, not a gap`() {
        reassembler.accept(packet(4_294_967_295L, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.accept(packet(0, index = 0, count = 1), nowMs = 0).framesMissingBefore).isFalse()
    }

    @Test
    fun `a frame exactly half the frameId ring away is not treated as newer`() {
        reassembler.accept(packet(0, index = 0, count = 1), nowMs = 0)

        assertThat(reassembler.accept(packet(2_147_483_648L, index = 0, count = 1), nowMs = 0).completed).isNull()
        assertThat(reassembler.accept(packet(2_147_483_647L, index = 0, count = 1), nowMs = 0).completed).isNotNull()
    }

    @Test
    fun `the first completed frame reports no missing frames`() {
        assertThat(reassembler.accept(packet(500, index = 0, count = 1), nowMs = 0).framesMissingBefore).isFalse()
    }
}
