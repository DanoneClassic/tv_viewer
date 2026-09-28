package dev.tvcast.transport.support

/**
 * Waits for [condition] by spinning, without sleeping; the deadline is only a safety net so a
 * broken implementation fails the test instead of hanging it.
 */
fun eventually(safetyMs: Long = 5_000, condition: () -> Boolean) {
    val deadline = System.nanoTime() + safetyMs * 1_000_000
    while (!condition()) {
        if (System.nanoTime() > deadline) throw AssertionError("condition not met within $safetyMs ms")
        Thread.onSpinWait()
    }
}
