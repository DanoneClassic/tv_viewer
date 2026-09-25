package dev.tvcast.protocol

/** A whole access unit rebuilt from all of its fragments. */
class ReassembledFrame(
    val frameId: Long,
    val isKeyframe: Boolean,
    val isCodecConfig: Boolean,
    val timestamp: Long,
    val data: ByteArray,
)

/**
 * What one [FrameReassembler.accept] call produced.
 *
 * [framesMissingBefore] is true when [completed] does not directly follow
 * the previous completed-or-discarded frame, i.e. some frame in between was
 * lost or discarded, so it may not be decodable (docs/protocol.md §4 rule 3).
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
 * Time is passed in as monotonic milliseconds; nothing here reads a clock.
 */
class FrameReassembler {
    private val pending = LinkedHashMap<Long, PendingFrame>()

    /** Newest frame already completed or discarded; its fragments and older ones are ignored. */
    private var floor: Long? = null

    var lateFrames: Long = 0
        private set
    var staleFrames: Long = 0
        private set

    fun isPending(frameId: Long): Boolean = frameId in pending

    fun accept(packet: MediaPacket, nowMs: Long): ReassemblyOutcome {
        val header = packet.header
        if (!isAfterFloor(header.frameId)) return nothingCompleted()
        val frame = pending.getOrPut(header.frameId) { PendingFrame(header) }
        if (!frame.add(header, packet.payload)) return nothingCompleted()
        return complete(frame)
    }

    fun expireStale(@Suppress("UNUSED_PARAMETER") nowMs: Long): List<Long> = emptyList()

    private fun complete(frame: PendingFrame): ReassemblyOutcome {
        val frameId = frame.first.frameId
        pending.remove(frameId)
        val late = pending.keys.filter { isNewer(frameId, than = it) }
        late.forEach(pending::remove)
        lateFrames += late.size
        val missingBefore = floor?.let { frameId != (it + 1) and U32_MASK } ?: false
        floor = frameId
        return ReassemblyOutcome(frame.toFrame(), late, missingBefore)
    }

    private fun isAfterFloor(frameId: Long): Boolean = floor?.let { isNewer(frameId, than = it) } ?: true

    private fun nothingCompleted() = ReassemblyOutcome(null, emptyList(), framesMissingBefore = false)

    private class PendingFrame(val first: MediaPacketHeader) {
        private val fragments = HashMap<Int, ByteArray>()

        /** Adds a fragment; returns true once the frame has every fragment. */
        fun add(header: MediaPacketHeader, payload: ByteArray): Boolean {
            if (header.fragmentCount != first.fragmentCount) return false
            fragments.putIfAbsent(header.fragmentIndex, payload)
            return fragments.size == first.fragmentCount
        }

        fun toFrame(): ReassembledFrame {
            val data = (0 until first.fragmentCount)
                .map(fragments::getValue)
                .fold(ByteArray(0), ByteArray::plus)
            return ReassembledFrame(first.frameId, first.keyframe, first.codecConfig, first.timestamp, data)
        }
    }

    private companion object {
        const val U32_MASK = 0xFFFF_FFFFL
        const val HALF_U32 = 0x8000_0000L

        /** u32 serial-number order: [a] is newer when it is less than half the ring ahead of [than]. */
        fun isNewer(a: Long, than: Long): Boolean {
            val ahead = (a - than) and U32_MASK
            return ahead in 1 until HALF_U32
        }
    }
}
