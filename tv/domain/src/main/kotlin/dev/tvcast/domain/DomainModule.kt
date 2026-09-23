package dev.tvcast.domain

/**
 * Marker for the `:domain` module (see docs/architecture.md). Its content is the
 * receiver session ([ReceiverSession]), pairing ([PinGenerator], [PairingVerifier])
 * and the ports it needs ([TrustStore], [RandomSource], [HmacSha256]).
 */
object DomainModule {
    const val NAME: String = "domain"
}
