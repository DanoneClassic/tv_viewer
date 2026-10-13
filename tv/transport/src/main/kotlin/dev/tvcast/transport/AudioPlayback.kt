package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import kotlin.concurrent.thread

/** The speaker as the media receiver drives it (:platform's AudioTrackSink on the TV). */
interface AudioSink {
    /** Starts playing a stream of [audio], taking 5 ms chunks from [source] on its own thread. */
    fun start(audio: AudioConfig, source: PcmSource)

    fun stop()
}

/** One opened audio output (an AudioTrack on the TV). */
interface PcmOutput {
    /**
     * Plays [chunk]; blocks while the output's buffer is full, which paces the playback thread in
     * real time. Throws when the output is dead (e.g. the audio device went away), which ends
     * playback; it must never return early over and over instead, or the thread would spin.
     */
    fun write(chunk: ByteArray)

    /** Called from another thread: ends playback, so a [write] blocked in progress (and any later one) returns. */
    fun stop()

    /** Frees the output; called once the playback thread has ended. */
    fun release()
}

/**
 * Plays a stream's audio on one dedicated thread (docs/architecture.md, "Threads"): it takes the
 * next 5 ms chunk from the [PcmSource] (silence when the jitter buffer has nothing) and writes it
 * to the [PcmOutput], whose blocking write paces the loop. Writing silence instead of waiting
 * keeps the output fed, so an underrun is a clean gap rather than a device glitch.
 *
 * [open] creates the output for a stream; [onPlaybackThread] runs first on the new thread (the TV
 * raises it to audio priority there). [start] and [stop] are single-threaded: only the media
 * receiver (on the control server's input loop) calls them.
 */
class AudioPlayback(
    private val open: (AudioConfig) -> PcmOutput,
    private val onPlaybackThread: () -> Unit = {},
) : AudioSink {
    private var playing: Playing? = null

    /** Stops a stream still playing, then opens an output for [audio] and starts the playback thread. */
    override fun start(audio: AudioConfig, source: PcmSource) {
        stop()
        val output = open(audio)
        val stream = Playing(output)
        stream.thread = thread(name = PLAYBACK_THREAD, isDaemon = true) { play(stream, source) }
        playing = stream
    }

    /** Unblocks and ends the playback thread, waits for it, and only then releases the output. */
    override fun stop() {
        val stream = playing ?: return
        playing = null
        stream.running = false
        stream.output.stop()
        stream.thread.join()
        stream.output.release()
    }

    private fun play(stream: Playing, source: PcmSource) {
        try {
            onPlaybackThread()
        } catch (e: Exception) {
            // No audio priority (e.g. refused by the system): play at normal priority rather than not at all.
        }
        try {
            while (stream.running) stream.output.write(source.nextChunk())
        } catch (e: Exception) {
            // A dead output (e.g. the audio device went away) ends this stream's sound; video goes on.
        }
    }

    private class Playing(val output: PcmOutput) {
        @Volatile
        var running = true
        lateinit var thread: Thread
    }

    private companion object {
        const val PLAYBACK_THREAD = "tvcast-audio-playback"
    }
}
