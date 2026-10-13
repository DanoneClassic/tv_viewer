package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig
import dev.tvcast.protocol.VideoReport

/** The UDP media side as the control server sees it; [UdpMediaReceiver] is the real one. */
interface MediaPipeline {
    /** Opens the media receiver for [config] and returns the UDP port announced in STREAM_STARTED. */
    fun start(config: StreamConfig): Int

    fun stop()

    /** The video counts since the previous call, or null when no stream is running (nothing to report). */
    fun takeReport(): VideoReport? = null
}
