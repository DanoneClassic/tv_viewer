package dev.tvcast.protocol

/**
 * docs/protocol.md §4 rule 6: the receiver's audio jitter buffer. Target
 * depth is 40 ms; playback starts once that much is buffered. If depth grows
 * past 120 ms (network burst outpacing playback), the oldest packets are
 * dropped until depth is back at the 40 ms target ("catch-up"). On
 * underrun (the queue runs dry while playing) output goes silent and the
 * buffer must reach the 40 ms target again before resuming.
 *
 * Pure and clock-free: depth is derived only from how many packets of
 * [packetDurationMs] each are queued, never from wall-clock time (skill
 * clean-architecture: :protocol has no I/O and no clocks). Generic in the
 * packet type [T] so it makes no assumption about how audio payloads are
 * represented; callers (:transport / :platform) supply the fixed-size PCM
 * chunks described in docs/protocol.md §3.3.
 *
 * Not thread-safe, by design: it has exactly one owner, [AudioReceivePath],
 * which in turn is only reached through :transport's AudioPlayoutBuffer and
 * its single lock (the UDP receive thread pushes, the playback thread pulls).
 */
class AudioJitterBuffer<T>(
    private val packetDurationMs: Int,
    private val targetDepthMs: Int = TARGET_DEPTH_MS,
    private val catchUpDepthMs: Int = CATCH_UP_DEPTH_MS,
) {
    init {
        require(packetDurationMs > 0) { "packetDurationMs must be positive" }
    }

    private val queue = ArrayDeque<T>()

    /** Only ever set true once [depthMs] reaches [targetDepthMs]. */
    var isPlaying: Boolean = false
        private set

    /** Buffered depth in milliseconds, derived from the queued packet count. */
    val depthMs: Int
        get() = queue.size * packetDurationMs

    /** Queues a fresh packet from the network. */
    fun push(packet: T) {
        queue.addLast(packet)
        if (depthMs > catchUpDepthMs) {
            dropOldestDownToTarget()
        }
        // No "not already playing" guard needed: setting isPlaying = true
        // when it is already true is a no-op, so checking first would only
        // be a no-observable-effect micro-optimisation (and an equivalent
        // mutant magnet for mutation testing).
        if (depthMs >= targetDepthMs) {
            isPlaying = true
        }
    }

    /** docs/protocol.md §4 rule 6 "catch-up": drop the oldest packets until back at the target. */
    private fun dropOldestDownToTarget() {
        while (depthMs > targetDepthMs) {
            queue.removeFirst()
        }
    }

    /**
     * Pulls the next packet for playback, or `null` for silence. Until
     * playback has started, every pull is silence and the queue is kept, so
     * it can fill up to [targetDepthMs]. An empty pull while playing is an
     * underrun: playback stops and [targetDepthMs] must be reached again (via
     * [push]) before it resumes.
     */
    fun pull(): T? {
        if (!isPlaying) return null
        val packet = queue.removeFirstOrNull()
        if (packet == null) {
            isPlaying = false
        }
        return packet
    }

    companion object {
        const val TARGET_DEPTH_MS = 40
        const val CATCH_UP_DEPTH_MS = 120
    }
}
