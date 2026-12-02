package dev.tvcast.transport.support

import dev.tvcast.domain.AudioConfig
import dev.tvcast.transport.AudioSink
import dev.tvcast.transport.PcmOutput
import dev.tvcast.transport.PcmSource
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.Semaphore

/**
 * Stands in for an AudioTrack: [write] blocks like a full track buffer until the test makes room
 * ([makeRoom]) or the output is stopped, which is how the real one paces the playback thread.
 */
class FakePcmOutput(private val failingWrite: Int? = null) : PcmOutput {
    val written = LinkedBlockingQueue<ByteArray>()
    private val room = Semaphore(0)
    private var writes = 0

    @Volatile
    var stops = 0
        private set

    @Volatile
    var releases = 0
        private set

    @Volatile
    var writing = false
        private set

    /** True if [release] came while a write was still blocked (the thread was not joined first). */
    @Volatile
    var releasedWhileWriting = false
        private set

    @Volatile
    private var stopped = false

    val writerThreads = CopyOnWriteArrayList<String>()

    override fun write(chunk: ByteArray) {
        writerThreads += Thread.currentThread().name
        if (writes++ == failingWrite) throw IllegalStateException("audio track is dead")
        writing = true
        try {
            room.acquire()
            if (!stopped) written.add(chunk)
        } finally {
            writing = false
        }
    }

    fun makeRoom(chunks: Int) = room.release(chunks)

    override fun stop() {
        stops++
        stopped = true
        room.release(Int.MAX_VALUE / 2)
    }

    override fun release() {
        if (writing) releasedWhileWriting = true
        releases++
    }
}

/** A source that hands out chunks numbered 1, 2, 3, … (each chunk's bytes all hold its number). */
class NumberedSource : PcmSource {
    private var next = 1

    @Synchronized
    override fun nextChunk(): ByteArray = ByteArray(960) { next.toByte() }.also { next++ }
}

/** Stands in for the speaker: records what it is asked to play and keeps the source to pull from. */
class RecordingAudioSink(private val failOnStart: Boolean = false) : AudioSink {
    val started = CopyOnWriteArrayList<AudioConfig>()

    @Volatile
    var source: PcmSource? = null
        private set

    @Volatile
    var stops = 0
        private set

    override fun start(audio: AudioConfig, source: PcmSource) {
        if (failOnStart) throw IllegalStateException("no audio output")
        started += audio
        this.source = source
    }

    override fun stop() {
        stops++
    }
}
