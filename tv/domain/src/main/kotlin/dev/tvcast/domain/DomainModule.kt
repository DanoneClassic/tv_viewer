package dev.tvcast.domain

/**
 * Marker for the `:domain` module. Real content (ReceiverSession,
 * PinGenerator, PairingVerifier, TrustStore port, HeartbeatMonitor,
 * ReceiverIdentity — see docs/architecture.md) lands starting with M2.
 */
object DomainModule {
    const val NAME: String = "domain"
}
