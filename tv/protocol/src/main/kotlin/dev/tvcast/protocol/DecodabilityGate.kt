package dev.tvcast.protocol

enum class FrameDecision { DECODE, DROP }

/** What to do with one completed frame, and whether to ask the sender for a keyframe now. */
data class GateResult(val decision: FrameDecision, val sendKeyframeRequest: Boolean)

/**
 * docs/protocol.md §4 rule 3: after a discarded or lost frame, P-frames are
 * not decodable, so frames are dropped until the next KEYFRAME, and
 * KEYFRAME_REQUEST is sent through [limiter].
 *
 * The gate starts closed: the decoder cannot start before a keyframe (which
 * also carries SPS/PPS). While closed, every loss and every dropped frame
 * asks the limiter again, so a lost keyframe is re-requested at the limited
 * rate instead of waiting for the sender's periodic one.
 *
 * Callers feed it frames in the order the reassembler completes them, and
 * report every discarded (late or stale) or skipped frame via [onFrameLost].
 */
class DecodabilityGate(private val limiter: KeyframeRequestLimiter) {
    private var awaitingKeyframe = true

    /** Records a lost frame; returns true when KEYFRAME_REQUEST should be sent now. */
    fun onFrameLost(nowMs: Long): Boolean {
        awaitingKeyframe = true
        return limiter.tryAcquire(nowMs)
    }

    fun onFrame(isKeyframe: Boolean, nowMs: Long): GateResult {
        if (isKeyframe) awaitingKeyframe = false
        if (awaitingKeyframe) return GateResult(FrameDecision.DROP, limiter.tryAcquire(nowMs))
        return GateResult(FrameDecision.DECODE, sendKeyframeRequest = false)
    }
}
