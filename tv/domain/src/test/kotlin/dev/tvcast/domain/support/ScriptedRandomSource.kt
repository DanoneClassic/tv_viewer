package dev.tvcast.domain.support

import dev.tvcast.domain.RandomSource

/**
 * Deterministic [RandomSource] for tests.
 *
 * `nextInt(bound)` returns the scripted values in order (each reduced modulo the
 * bound the caller asked for), then keeps repeating the last one.
 * `nextBytes(size)` returns `size` bytes counting up from [firstByte], and every
 * call starts one higher, so consecutive nonces and tokens differ.
 */
class ScriptedRandomSource(
    vararg ints: Int,
    private var firstByte: Int = 0,
) : RandomSource {
    private val scripted = ArrayDeque(ints.toList().ifEmpty { listOf(0) })

    override fun nextInt(bound: Int): Int {
        val value = if (scripted.size > 1) scripted.removeFirst() else scripted.first()
        return value.mod(bound)
    }

    override fun nextBytes(size: Int): ByteArray {
        val start = firstByte++
        return ByteArray(size) { (start + it).toByte() }
    }
}
