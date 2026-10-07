package dev.tvcast.receivercli

import dev.tvcast.domain.RandomSource

/**
 * Test-only: makes the PIN a known value so an interop test can type it, while nonces and tokens
 * keep coming from [delegate]. The only [RandomSource.nextInt] caller in the receiver is the PIN draw.
 */
class FixedPinRandomSource(pin: String, private val delegate: RandomSource) : RandomSource {
    private val value = pin.toInt()

    override fun nextInt(bound: Int): Int = value

    override fun nextBytes(size: Int): ByteArray = delegate.nextBytes(size)
}
