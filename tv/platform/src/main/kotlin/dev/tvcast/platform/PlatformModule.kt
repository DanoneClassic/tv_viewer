package dev.tvcast.platform

/**
 * Marker for the `:platform` module. Real content (NsdAdvertiser,
 * MediaCodecVideoSink, AudioTrackSink, PrefsTrustStore — see
 * docs/architecture.md) lands with the transport/media tasks. Keep these
 * adapters thin: decisions live in :domain and :protocol, which stay unit
 * testable on the plain JVM.
 */
object PlatformModule {
    const val NAME: String = "platform"
}
