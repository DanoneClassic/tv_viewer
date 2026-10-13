package dev.tvcast.domain

/** Something the TV holds only while a stream runs (T8.5): a Wi-Fi low-latency lock, the screen kept on. */
interface StreamingHold {
    fun acquire()

    fun release()
}

/**
 * Takes [hold] when a stream starts and gives it back when the stream ends, whatever ends it, so
 * the radio and the screen stay awake exactly while there is a picture to show. Fed every session
 * state; a running stream's own updates (heartbeats, reports) change nothing.
 *
 * Not thread-safe: fed from one thread.
 */
class StreamingHoldDriver(private val hold: StreamingHold) {
    private var held = false

    fun onState(state: SessionState) {
        val streaming = state is SessionState.Streaming
        if (streaming == held) return
        held = streaming
        if (streaming) hold.acquire() else hold.release()
    }

    /** Gives the hold back if it is taken (teardown). */
    fun close() {
        if (!held) return
        held = false
        hold.release()
    }
}
