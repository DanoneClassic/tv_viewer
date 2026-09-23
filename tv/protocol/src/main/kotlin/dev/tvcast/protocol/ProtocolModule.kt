package dev.tvcast.protocol

/**
 * Marker for the `:protocol` module. Real content (ControlFrameCodec,
 * ControlMessage, MediaPacketHeader, FrameReassembler, LossTracker,
 * DecodabilityGate, KeyframeRequestLimiter, AudioJitterBuffer — see
 * docs/architecture.md) lands starting with M1 (T1.4).
 */
object ProtocolModule {
    const val NAME: String = "protocol"
}
