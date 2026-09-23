package dev.tvcast.domain

/**
 * Port for cryptographically strong randomness (docs/protocol.md §2.4: "drawn uniformly
 * from a CSPRNG"). The domain never creates its own random generator; the adapter
 * (a `SecureRandom` wrapper in :transport / :platform) is injected by the app.
 */
interface RandomSource {
    /** A uniformly distributed value in `0 until bound`. */
    fun nextInt(bound: Int): Int

    /** [size] uniformly random bytes. */
    fun nextBytes(size: Int): ByteArray
}
