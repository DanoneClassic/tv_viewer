package dev.tvcast.protocol

/**
 * The receiver's audio path from one UDP datagram to the speaker (docs/protocol.md §3.1, §3.3,
 * §4.6; specs/features/receiver/audio_receive_path.feature): decode the header, keep only
 * single-fragment audio packets of exactly 5 ms of PCM, order them by their sample-index
 * timestamp and queue them in the [AudioJitterBuffer]; the player takes 5 ms chunks out of it.
 *
 * Ordering, relative to the last queued packet, in whole packets of [FRAMES_PER_PACKET] samples:
 * - one ahead: in order;
 * - two to [MAX_FILLED_PACKETS] + 1 ahead: the missing packets are queued as silence first, so
 *   loss does not shrink the buffer and the audio after it plays at its own time, not early;
 * - the same or up to [MAX_FILLED_PACKETS] behind: a duplicate or late packet, dropped (its
 *   playout time has passed);
 * - further either way: a discontinuity (the sender paused or restarted its clock), queued as is.
 * The u32 timestamp wraps, so the difference is taken modulo 2³² and read as signed.
 *
 * Audio is not part of RECEIVER_REPORT (docs/protocol.md §4.8 counts video only), so nothing is
 * counted here.
 *
 * Not thread-safe: it has a single owner (:transport's AudioPlayoutBuffer, under its one lock).
 */
class AudioReceivePath(startDepthMs: Int = AudioJitterBuffer.TARGET_DEPTH_MS) {
    private val buffer = AudioJitterBuffer<ByteArray>(PACKET_DURATION_MS, targetDepthMs = startDepthMs)

    /** Timestamp of the last queued packet, or null before the first one. */
    private var lastTimestamp: Long? = null

    /** Buffered audio in milliseconds, silence fills included. */
    val depthMs: Int get() = buffer.depthMs

    /** Handles one datagram from the media port; anything but a well-formed audio packet is ignored. */
    fun onDatagram(datagram: ByteArray) {
        val packet = (MediaPacket.decode(datagram) as? MediaDecodeResult.Ok)?.packet ?: return
        if (isPlayable(packet)) queueInOrder(packet.payload, packet.header.timestamp)
    }

    private fun queueInOrder(pcm: ByteArray, timestamp: Long) {
        val ahead = lastTimestamp?.let { packetsAhead(timestamp, it) } ?: 1
        if (ahead in -MAX_FILLED_PACKETS..0) return
        if (ahead in 2..MAX_FILLED_PACKETS + 1) repeat(ahead - 1) { buffer.push(silence()) }
        buffer.push(pcm)
        lastTimestamp = timestamp
    }

    /** The next 5 ms of PCM to play ([PACKET_BYTES] bytes): queued audio, or silence. */
    fun nextChunk(): ByteArray = buffer.pull() ?: silence()

    private fun isPlayable(packet: MediaPacket): Boolean =
        packet.header.stream == Stream.AUDIO && packet.header.fragmentCount == 1 && packet.payload.size == PACKET_BYTES

    private fun silence() = ByteArray(PACKET_BYTES)

    companion object {
        const val SAMPLE_RATE = 48_000
        const val CHANNELS = 2
        const val FRAMES_PER_PACKET = 240
        const val PACKET_BYTES = FRAMES_PER_PACKET * CHANNELS * 2
        const val PACKET_DURATION_MS = 5

        /** The largest gap filled with silence: 40 ms, the jitter buffer's target depth. */
        const val MAX_FILLED_PACKETS = AudioJitterBuffer.TARGET_DEPTH_MS / PACKET_DURATION_MS

        /** Whole packets [timestamp] is ahead of [last] (negative: behind), across the u32 wrap. */
        private fun packetsAhead(timestamp: Long, last: Long): Int =
            Math.floorDiv((timestamp - last).toInt(), FRAMES_PER_PACKET)
    }
}
