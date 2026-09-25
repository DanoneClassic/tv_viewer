package dev.tvcast.transport

import dev.tvcast.domain.StreamConfig

/** The UDP media side as the control server sees it; the real receiver lands with M4. */
interface MediaPipeline {
    /** Opens the media receiver for [config] and returns the UDP port announced in STREAM_STARTED. */
    fun start(config: StreamConfig): Int

    fun stop()
}
