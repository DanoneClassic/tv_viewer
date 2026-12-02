package dev.tvcast.protocol

/** A whole access unit rebuilt from all of its fragments. */
class ReassembledFrame(
    val frameId: Long,
    val isKeyframe: Boolean,
    val isCodecConfig: Boolean,
    val timestamp: Long,
    val data: ByteArray,
    /** Monotonic ms at which the frame's last fragment arrived; the start of its receive-to-render time. */
    val arrivedAtMs: Long = 0,
)

/**
 * What one [FrameReassembler.accept] call produced.
 *
 * [framesMissingBefore] is true when [completed] does not directly follow
 * the previous completed-or-discarded frame, i.e. some frame in between was
 * lost or discarded, so it may not be decodable (docs/protocol.md §4 rule 3).
 *
 * Ordering contract: every id in [discardedFrameIds] is older than
 * [completed]. Report the discards (and [framesMissingBefore]) to
 * [DecodabilityGate.onFrameLost] before passing [completed] to
 * [DecodabilityGate.onFrame], or a keyframe that made an older frame late
 * re-closes the gate behind itself; [DecodabilityGate.admit] does this.
 */
data class ReassemblyOutcome(
    val completed: ReassembledFrame?,
    val discardedFrameIds: List<Long>,
    val framesMissingBefore: Boolean,
)

/**
 * Rebuilds frames from media packets (docs/protocol.md §4 rules 1, 2 and 5):
 * a frame completes once all `fragmentCount` fragments arrived (duplicates
 * ignored); completing frame N discards every older incomplete frame as late;
 * a frame is never held back for an older one. frameIds are compared with
 * u32 serial-number arithmetic, so the frame after 2^32 - 1 is 0.
 *
 * An incomplete frame whose last fragment arrived more than [staleLimitMs]
 * ago is discarded as stale (a large keyframe may take longer than that to
 * arrive in total, so the clock restarts at every fragment) ([expireStale], also run on every [accept]).
 *
 * Time is passed in as monotonic milliseconds; nothing here reads a clock.
 *
 * Not thread-safe: owned by the single receive-loop thread or coroutine,
 * with no external synchronisation.
 */
class FrameReassembler(private val staleLimitMs: Long = DEFAULT_STALE_LIMIT_MS) {
    // Declared as the Kotlin interface so reads carry no platform-type null checks.
    private val pending: MutableMap<Long, PendingFrame> = LinkedHashMap()

    /** Newest frame already completed or discarded; its fragments and older ones are ignored. */
    private var floor: Long? = null

    var lateFrames: Long = 0
        private set
    var staleFrames: Long = 0
        private set

    fun isPending(frameId: Long): Boolean = frameId in pending

    fun accept(packet: MediaPacket, nowMs: Long): ReassemblyOutcome {
        val stale = expireStale(nowMs)
        val header = packet.header
        if (!isAfterFloor(header.frameId)) return nothingCompleted(stale)
        val frame = pending.getOrPut(header.frameId) { PendingFrame(header, nowMs) }
        frame.lastArrivalMs = nowMs
        if (!frame.add(header, packet.payload)) return nothingCompleted(stale)
        return complete(frame, stale, nowMs)
    }

    /** Discards incomplete frames older than the stale limit at [nowMs]; returns their frameIds. */
    fun expireStale(nowMs: Long): List<Long> {
        val stale = pending.values.filter { nowMs - it.lastArrivalMs > staleLimitMs }.map { it.first.frameId }
        stale.forEach { discard(it) }
        staleFrames += stale.size
        return stale
    }

    private fun complete(frame: PendingFrame, stale: List<Long>, arrivedAtMs: Long): ReassemblyOutcome {
        val frameId = frame.first.frameId
        val late = pending.keys.filter { isNewer(frameId, than = it) }
        late.forEach(pending::remove)
        lateFrames += late.size
        val missingBefore = floor?.let { frameId != (it + 1) and U32_MASK } ?: false
        discard(frameId)
        return ReassemblyOutcome(frame.toFrame(arrivedAtMs), stale + late, missingBefore)
    }

    /** Forgets [frameId] and ignores its fragments, and those of older frames, from now on. */
    private fun discard(frameId: Long) {
        pending.remove(frameId)
        if (isAfterFloor(frameId)) floor = frameId
    }

    private fun isAfterFloor(frameId: Long): Boolean = floor?.let { isNewer(frameId, than = it) } ?: true

    private fun nothingCompleted(stale: List<Long>) = ReassemblyOutcome(null, stale, framesMissingBefore = false)

    private class PendingFrame(val first: MediaPacketHeader, var lastArrivalMs: Long) {
        private val fragments: MutableMap<Int, ByteArray> = HashMap()

        /** Adds a fragment; returns true once the frame has every fragment. */
        fun add(header: MediaPacketHeader, payload: ByteArray): Boolean {
            if (header.fragmentCount != first.fragmentCount) return false
            fragments.putIfAbsent(header.fragmentIndex, payload)
            return fragments.size == first.fragmentCount
        }

        fun toFrame(arrivedAtMs: Long): ReassembledFrame {
            // One allocation for the whole access unit: a 1080p keyframe can be
            // ~100 fragments, and this runs on the receive path.
            val data = ByteArray(fragments.values.sumOf { it.size })
            var offset = 0
            for (index in 0 until first.fragmentCount) {
                val payload = fragments.getValue(index)
                payload.copyInto(data, offset)
                offset += payload.size
            }
            return ReassembledFrame(first.frameId, first.keyframe, first.codecConfig, first.timestamp, data, arrivedAtMs)
        }
    }

    companion object {
        /** docs/protocol.md §4 rule 5. */
        const val DEFAULT_STALE_LIMIT_MS = 100L
        private const val U32_MASK = 0xFFFF_FFFFL
        private const val HALF_U32 = 0x8000_0000L

        /** u32 serial-number order: [a] is newer when it is less than half the ring ahead of [than]. */
        private fun isNewer(a: Long, than: Long): Boolean {
            val ahead = (a - than) and U32_MASK
            return ahead in 1 until HALF_U32
        }
    }
}
