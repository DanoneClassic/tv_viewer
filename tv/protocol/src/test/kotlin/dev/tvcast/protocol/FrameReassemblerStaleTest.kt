package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** docs/protocol.md §4 rule 5 beyond the feature: how stale discards are surfaced. */
class FrameReassemblerStaleTest {
    private val reassembler = FrameReassembler()

    private fun packet(frameId: Long, index: Int, count: Int) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, false, false, sequence = 0, frameId, timestamp = 0, index, count),
        byteArrayOf(index.toByte()),
    )

    @Test
    fun `expiry returns the frames it discarded`() {
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)
        reassembler.accept(packet(6, index = 0, count = 2), nowMs = 50)

        assertThat(reassembler.expireStale(nowMs = 120)).containsExactly(5)
        assertThat(reassembler.isPending(6)).isTrue()
        assertThat(reassembler.staleFrames).isEqualTo(1)
    }

    @Test
    fun `staleness counts from a frame's latest fragment, not its first`() {
        reassembler.accept(packet(5, index = 0, count = 3), nowMs = 0)
        reassembler.accept(packet(5, index = 1, count = 3), nowMs = 90)

        assertThat(reassembler.expireStale(nowMs = 101)).isEmpty()
        assertThat(reassembler.expireStale(nowMs = 191)).containsExactly(5)
    }

    @Test
    fun `an arriving fragment first expires stale frames and reports them`() {
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)

        val outcome = reassembler.accept(packet(6, index = 0, count = 2), nowMs = 101)

        assertThat(outcome.discardedFrameIds).containsExactly(5)
        assertThat(reassembler.isPending(5)).isFalse()
        assertThat(reassembler.isPending(6)).isTrue()
    }

    @Test
    fun `a stale frame is not late as well`() {
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)

        reassembler.accept(packet(6, index = 0, count = 1), nowMs = 101)

        assertThat(reassembler.staleFrames).isEqualTo(1)
        assertThat(reassembler.lateFrames).isZero()
    }

    @Test
    fun `a stale-discarded frame is not rebuilt even if all its fragments arrive again`() {
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)
        reassembler.expireStale(nowMs = 101)

        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 110)

        assertThat(reassembler.accept(packet(5, index = 1, count = 2), nowMs = 110).completed).isNull()
    }

    @Test
    fun `the frame after a stale discard follows it without a gap`() {
        reassembler.accept(packet(4, index = 0, count = 1), nowMs = 0)
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)
        reassembler.expireStale(nowMs = 101)

        assertThat(reassembler.accept(packet(6, index = 0, count = 1), nowMs = 110).framesMissingBefore).isFalse()
    }

    @Test
    fun `when several frames go stale together the newest of them bounds what is ignored`() {
        // 6 is seen before 5 (reordered), so discovery order is not frameId order.
        reassembler.accept(packet(6, index = 0, count = 2), nowMs = 0)
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)
        reassembler.expireStale(nowMs = 101)

        reassembler.accept(packet(6, index = 0, count = 2), nowMs = 110)
        assertThat(reassembler.accept(packet(6, index = 1, count = 2), nowMs = 110).completed).isNull()
        assertThat(reassembler.accept(packet(7, index = 0, count = 1), nowMs = 110).framesMissingBefore).isFalse()
    }

    @Test
    fun `nothing is discarded while every incomplete frame is fresh`() {
        reassembler.accept(packet(5, index = 0, count = 2), nowMs = 0)

        assertThat(reassembler.expireStale(nowMs = 100)).isEmpty()
    }

    @Test
    fun `the stale limit can be configured`() {
        val strict = FrameReassembler(staleLimitMs = 20)
        strict.accept(packet(5, index = 0, count = 2), nowMs = 0)

        assertThat(strict.expireStale(nowMs = 21)).containsExactly(5)
    }
}
