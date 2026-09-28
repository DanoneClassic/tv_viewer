package dev.tvcast.transport

import dev.tvcast.domain.RandomSource
import java.security.SecureRandom

/**
 * Production [RandomSource] (docs/protocol.md §2.4: PIN, nonce and token come from a CSPRNG).
 * [nextInt] hands the bound to [SecureRandom.nextInt] itself, which rejects out-of-range
 * draws, instead of reducing a raw int modulo the bound (that would bias the PIN).
 */
class SecureRandomSource(private val random: SecureRandom = SecureRandom()) : RandomSource {
    override fun nextInt(bound: Int): Int = random.nextInt(bound)

    override fun nextBytes(size: Int): ByteArray = ByteArray(size).also(random::nextBytes)
}
