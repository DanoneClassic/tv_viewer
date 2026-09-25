package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Feeding the gate from real reassembly outcomes: losses carried by an
 * outcome must close the gate before its completed frame is judged, so a
 * keyframe that makes an older frame late still reopens the gate.
 */
class DecodabilityGateOutcomeTest {
    private val reassembler = FrameReassembler()
    private val gate = DecodabilityGate(KeyframeRequestLimiter())

    private fun packet(frameId: Long, index: Int = 0, count: Int = 1, keyframe: Boolean = false) = MediaPacket(
        MediaPacketHeader(Stream.VIDEO, keyframe, keyframe, sequence = 0, frameId, timestamp = 0, index, count),
        byteArrayOf(frameId.toByte()),
    )

    private fun admit(packet: MediaPacket, nowMs: Long = 0): AdmittedFrame =
        gate.admit(reassembler.accept(packet, nowMs), nowMs)

    @Test
    fun `a keyframe that makes an older frame late reopens the gate for the frames after it`() {
        admit(packet(9, keyframe = true))
        admit(packet(10, index = 0, count = 2))

        val idr = admit(packet(11, keyframe = true))

        assertThat(idr.frame?.frameId).isEqualTo(11)
        assertThat(admit(packet(12)).frame?.frameId).isEqualTo(12)
    }

    @Test
    fun `a late discard closes the gate and asks for a keyframe`() {
        admit(packet(9, keyframe = true))
        admit(packet(10, index = 0, count = 2))

        val next = admit(packet(11))

        assertThat(next.frame).isNull()
        assertThat(next.sendKeyframeRequest).isTrue()
    }

    @Test
    fun `a stale discard with no completed frame asks for a keyframe`() {
        admit(packet(9, keyframe = true))
        admit(packet(10, index = 0, count = 2), nowMs = 0)

        val outcome = gate.admit(reassembler.accept(packet(11, index = 0, count = 2), nowMs = 101), nowMs = 101)

        assertThat(outcome.frame).isNull()
        assertThat(outcome.sendKeyframeRequest).isTrue()
        assertThat(admit(packet(11, index = 1, count = 2), nowMs = 102).frame).isNull()
    }

    @Test
    fun `a frame after a wholly missing frame is dropped and asks for a keyframe`() {
        admit(packet(9, keyframe = true))

        val next = admit(packet(11))

        assertThat(next.frame).isNull()
        assertThat(next.sendKeyframeRequest).isTrue()
    }

    @Test
    fun `a second loss within 250 ms does not ask again`() {
        admit(packet(9, keyframe = true))
        admit(packet(11), nowMs = 0)

        assertThat(admit(packet(13), nowMs = 100).sendKeyframeRequest).isFalse()
    }

    @Test
    fun `a P-frame before any keyframe asks for one without a loss`() {
        val first = admit(packet(9))

        assertThat(first.frame).isNull()
        assertThat(first.sendKeyframeRequest).isTrue()
    }

    @Test
    fun `contiguous decodable frames are handed on without a request`() {
        assertThat(admit(packet(9, keyframe = true)).frame?.frameId).isEqualTo(9)

        val next = admit(packet(10))

        assertThat(next.frame?.frameId).isEqualTo(10)
        assertThat(next.sendKeyframeRequest).isFalse()
    }

    @Test
    fun `an outcome with nothing completed or lost changes nothing`() {
        admit(packet(9, keyframe = true))

        val partial = admit(packet(10, index = 0, count = 2))

        assertThat(partial.frame).isNull()
        assertThat(partial.sendKeyframeRequest).isFalse()
        assertThat(admit(packet(10, index = 1, count = 2)).frame?.frameId).isEqualTo(10)
    }
}
