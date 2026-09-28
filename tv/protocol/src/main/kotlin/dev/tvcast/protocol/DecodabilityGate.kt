package dev.tvcast.protocol

enum class FrameDecision { DECODE, DROP }

/** What to do with one completed frame, and whether to ask the sender for a keyframe now. */
data class GateResult(val decision: FrameDecision, val sendKeyframeRequest: Boolean)

/** The frame to hand to the decoder (null when none completed or it was dropped), and whether to send KEYFRAME_REQUEST. */
data class AdmittedFrame(val frame: ReassembledFrame?, val sendKeyframeRequest: Boolean)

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
 * Ordering contract: losses must reach the gate before the frame that
 * revealed them. Every frame an outcome discards is older than the frame it
 * completes, so reporting the loss after the frame would re-close the gate
 * right behind a keyframe that just reopened it and freeze the picture
 * until the next one. [admit] applies a [ReassemblyOutcome] in that order;
 * prefer it over calling [onFrameLost] and [onFrame] by hand.
 *
 * Not thread-safe: owned by the single receive-loop thread or coroutine,
 * with no external synchronisation.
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

    /** Applies one reassembly outcome: its losses first, then its completed frame. */
    fun admit(outcome: ReassemblyOutcome, nowMs: Long): AdmittedFrame {
        val lost = outcome.discardedFrameIds.isNotEmpty() || outcome.framesMissingBefore
        val lossRequest = lost && onFrameLost(nowMs)
        val frame = outcome.completed ?: return AdmittedFrame(null, lossRequest)
        val result = onFrame(frame.isKeyframe, nowMs)
        val decodable = frame.takeIf { result.decision == FrameDecision.DECODE }
        return AdmittedFrame(decodable, lossRequest || result.sendKeyframeRequest)
    }
}
