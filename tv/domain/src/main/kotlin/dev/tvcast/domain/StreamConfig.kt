package dev.tvcast.domain

/**
 * The domain's own view of a STREAM_START request (docs/protocol.md §2.2). It mirrors
 * the wire payload but deliberately does not depend on :protocol; the transport maps
 * between the two.
 */
data class StreamConfig(val video: VideoConfig, val audio: AudioConfig?)

data class VideoConfig(val codec: String, val width: Int, val height: Int, val fps: Int, val bitrate: Int)

data class AudioConfig(val codec: String, val sampleRate: Int, val channels: Int)
