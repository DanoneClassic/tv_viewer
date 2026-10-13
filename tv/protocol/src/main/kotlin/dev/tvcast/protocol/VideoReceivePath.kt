package dev.tvcast.protocol

/** Where decodable frames go (the video decoder); false when it could not take [frame]. */
fun interface VideoFrameSink {
    fun offer(frame: ReassembledFrame): Boolean

    /**
     * Whether there is somewhere to render right now (docs/protocol.md §4.9). A frame that is
     * declined while this is false is not a loss.
     */
    val canRender: Boolean get() = true
}

/** The video side of RECEIVER_REPORT (docs/protocol.md §2.2), since the previous report. */
data class VideoReport(val received: Long, val lost: Long, val lateFrames: Long)

/** What was measured on the video path since the previous call to [VideoReceivePath.takeMeasurements]. */
data class VideoMeasurements(val jitterMs: Long)

/**
 * The receiver's video path from one UDP datagram to the decoder (docs/protocol.md §3.1, §4
 * rules 1-5): decode the header, count the packet for loss, reassemble, and let the
 * [DecodabilityGate] admit the frame, losses first. A frame the [sink] declines is a lost
 * frame too, so the gate closes until the next keyframe, unless the sink has no surface to render to
 * (docs/protocol.md §4.9): then nothing is judged and nothing is requested until a surface appears.
 *
 * Datagrams that are not video (audio, malformed) are ignored here.
 *
 * Not thread-safe: owned by the single receive loop, with no external synchronisation.
 */
class VideoReceivePath(
    private val sink: VideoFrameSink,
    staleLimitMs: Long = FrameReassembler.DEFAULT_STALE_LIMIT_MS,
    keyframeRequestIntervalMs: Long = KeyframeRequestLimiter.DEFAULT_MIN_INTERVAL_MS,
) {
    private val loss = LossTracker()
    private val reassembler = FrameReassembler(staleLimitMs)
    private val gate = DecodabilityGate(KeyframeRequestLimiter(keyframeRequestIntervalMs))
    private val jitter = JitterMeter()

    /** Late and stale frames already reported. */
    private var reportedDiscards = 0L

    /** Handles one datagram received at [nowMs]; true when KEYFRAME_REQUEST should be sent now. */
    fun onDatagram(datagram: ByteArray, nowMs: Long): Boolean {
        val packet = (MediaPacket.decode(datagram) as? MediaDecodeResult.Ok)?.packet ?: return false
        if (packet.header.stream != Stream.VIDEO) return false
        loss.onPacket(packet.header.sequence)
        val outcome = reassembler.accept(packet, nowMs)
        outcome.completed?.let { jitter.onFrame(it.timestamp, nowMs) }
        // Nothing can be shown, so nothing is decided: onSurfaceAvailable closes the gate when that changes.
        if (!sink.canRender) return false
        val admitted = gate.admit(outcome, nowMs)
        val frame = admitted.frame ?: return admitted.sendKeyframeRequest
        val declinedRequest = !sink.offer(frame) && sink.canRender && gate.onFrameLost(nowMs)
        return admitted.sendKeyframeRequest || declinedRequest
    }

    /** A video surface appeared (docs/protocol.md §4.9); true when KEYFRAME_REQUEST should be sent now. */
    fun onSurfaceAvailable(nowMs: Long): Boolean = gate.onFrameLost(nowMs)

    /** The counts since the previous report; the next report starts from zero. */
    fun takeReport(): VideoReport {
        val discards = reassembler.lateFrames + reassembler.staleFrames
        val packets = loss.takeReport()
        val report = VideoReport(packets.received, packets.lost, discards - reportedDiscards)
        reportedDiscards = discards
        return report
    }

    /** The measurements since the previous call; the next ones start from zero. */
    fun takeMeasurements(): VideoMeasurements = VideoMeasurements(jitter.take())
}
