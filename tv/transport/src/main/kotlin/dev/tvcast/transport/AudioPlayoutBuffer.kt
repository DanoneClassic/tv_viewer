package dev.tvcast.transport

import dev.tvcast.protocol.AudioJitterBuffer
import dev.tvcast.protocol.AudioReceivePath

/** Where the player takes its audio from: 5 ms of PCM per call, silence when there is none. */
fun interface PcmSource {
    fun nextChunk(): ByteArray
}

/**
 * The one way to reach a stream's [AudioReceivePath] and the [AudioJitterBuffer] inside it, which
 * are not thread-safe. Thread ownership (docs/architecture.md, "Threads"):
 * - the UDP receive thread calls [offer] for every audio datagram;
 * - the playback thread (AudioPlayback, owned by the audio sink) calls [nextChunk] every 5 ms;
 * - both go through [lock], held only for the in-memory queue operation and never across I/O,
 *   so the receive loop is never held up by a blocking AudioTrack write.
 * The path is created here and never handed out, so no other thread can reach it.
 */
class AudioPlayoutBuffer(startDepthMs: Int = AudioJitterBuffer.TARGET_DEPTH_MS) : PcmSource {
    private val lock = Any()
    private val path = AudioReceivePath(startDepthMs)

    /** Receive thread: queues [datagram] if it is a playable audio packet. */
    fun offer(datagram: ByteArray) = synchronized(lock) { path.onDatagram(datagram) }

    /** Playback thread: the next 5 ms to play. */
    override fun nextChunk(): ByteArray = synchronized(lock) { path.nextChunk() }
}
