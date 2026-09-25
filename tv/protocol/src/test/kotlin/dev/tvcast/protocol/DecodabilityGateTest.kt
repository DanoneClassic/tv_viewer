package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Behaviour beyond keyframe_requests.feature: the gate's state before any
 * keyframe has been seen, and re-requesting while it waits for one.
 */
class DecodabilityGateTest {
    private val gate = DecodabilityGate(KeyframeRequestLimiter())

    @Test
    fun `a stream starts decodable only from its first keyframe`() {
        assertThat(gate.onFrame(isKeyframe = false, nowMs = 0).decision).isEqualTo(FrameDecision.DROP)
        assertThat(gate.onFrame(isKeyframe = true, nowMs = 10).decision).isEqualTo(FrameDecision.DECODE)
        assertThat(gate.onFrame(isKeyframe = false, nowMs = 20).decision).isEqualTo(FrameDecision.DECODE)
    }

    @Test
    fun `a P-frame before any keyframe asks for one`() {
        assertThat(gate.onFrame(isKeyframe = false, nowMs = 0).sendKeyframeRequest).isTrue()
    }

    @Test
    fun `decodable frames never ask for a keyframe`() {
        gate.onFrame(isKeyframe = true, nowMs = 0)

        val next = gate.onFrame(isKeyframe = false, nowMs = 1_000)

        assertThat(next.sendKeyframeRequest).isFalse()
        assertThat(gate.onFrame(isKeyframe = true, nowMs = 2_000).sendKeyframeRequest).isFalse()
    }

    @Test
    fun `while waiting for a keyframe dropped frames repeat the request at the limited rate`() {
        gate.onFrameLost(nowMs = 0)

        assertThat(gate.onFrame(isKeyframe = false, nowMs = 100).sendKeyframeRequest).isFalse()
        assertThat(gate.onFrame(isKeyframe = false, nowMs = 250).sendKeyframeRequest).isTrue()
    }

    @Test
    fun `a loss after the gate reopened closes it again`() {
        gate.onFrame(isKeyframe = true, nowMs = 0)
        gate.onFrameLost(nowMs = 10)

        assertThat(gate.onFrame(isKeyframe = false, nowMs = 20).decision).isEqualTo(FrameDecision.DROP)
    }
}
