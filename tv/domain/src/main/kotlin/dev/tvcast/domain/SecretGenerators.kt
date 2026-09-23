package dev.tvcast.domain

import java.util.Base64

/** The per-pairing nonce (docs/protocol.md §2.4): 16 random bytes, standard padded base64. */
@JvmInline
value class Nonce(val base64: String) {
    fun bytes(): ByteArray = Base64.getDecoder().decode(base64)
}

/** Draws the 4-digit PIN shown on the TV, `0000`–`9999`, uniformly. */
class PinGenerator(private val random: RandomSource) {
    fun next(): String = random.nextInt(PIN_SPACE).toString().padStart(PIN_DIGITS, '0')

    private companion object {
        const val PIN_SPACE = 10_000
        const val PIN_DIGITS = 4
    }
}

/** Draws a fresh [Nonce] for each pairing window. */
class NonceGenerator(private val random: RandomSource) {
    fun next(): Nonce = Nonce(Base64.getEncoder().encodeToString(random.nextBytes(NONCE_BYTES)))

    private companion object {
        const val NONCE_BYTES = 16
    }
}

/** Draws the long-lived pairingToken issued after a successful pairing. */
class TokenGenerator(private val random: RandomSource) {
    fun next(): String = Base64.getEncoder().encodeToString(random.nextBytes(TOKEN_BYTES))

    private companion object {
        const val TOKEN_BYTES = 32
    }
}
