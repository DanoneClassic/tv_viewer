package dev.tvcast.transport

/**
 * Monotonic milliseconds for the `now` that [dev.tvcast.domain.ReceiverSession] expects.
 * Wall-clock time would jump with NTP or user changes and fire timeouts spuriously.
 */
fun interface MonotonicClock {
    fun nowMs(): Long
}

class SystemMonotonicClock(private val nanoTime: () -> Long = System::nanoTime) : MonotonicClock {
    override fun nowMs(): Long = nanoTime() / NANOS_PER_MILLI

    private companion object {
        const val NANOS_PER_MILLI = 1_000_000L
    }
}
