package dev.tvcast.platform

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Process
import dev.tvcast.domain.AudioConfig
import dev.tvcast.protocol.AudioReceivePath
import dev.tvcast.transport.AudioPlayback
import dev.tvcast.transport.AudioSink
import dev.tvcast.transport.PcmOutput

/**
 * The TV's speaker for [AudioSink]: a low-latency AudioTrack per stream, fed by [AudioPlayback]'s
 * dedicated playback thread (raised to audio priority) from the stream's jitter buffer. Which
 * chunk to play, silence and catch-up are decided in :protocol; the thread is :transport's; this
 * class only opens the track.
 */
class AudioTrackSink : AudioSink by AudioPlayback(
    open = AudioTrackOutput::open,
    onPlaybackThread = { Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO) },
)

/**
 * The AudioTrack's own buffer in bytes: the device minimum (every byte of it is latency), but
 * never under two 5 ms packets, so one late wake-up of the playback thread does not starve the
 * device. [minBufferSize] is AudioTrack.getMinBufferSize's answer, which is ≤ 0 on an error.
 */
fun audioTrackBufferBytes(minBufferSize: Int): Int = maxOf(minBufferSize, MIN_TRACK_BUFFER_BYTES)

/**
 * AudioTrack.write reports a dead or broken track as a negative result instead of throwing; this
 * turns it into the exception that ends AudioPlayback's loop (it would otherwise spin at audio
 * priority). A short count (after a pause) is not an error.
 */
fun checkAudioTrackWrite(result: Int) {
    check(result >= 0) { "AudioTrack write failed: $result" }
}

private const val MIN_TRACK_BUFFER_BYTES = 2 * AudioReceivePath.PACKET_BYTES

/** One started AudioTrack: 16-bit stereo PCM in stream mode, written from the playback thread. */
private class AudioTrackOutput(private val track: AudioTrack) : PcmOutput {
    override fun write(chunk: ByteArray) {
        checkAudioTrackWrite(track.write(chunk, 0, chunk.size, AudioTrack.WRITE_BLOCKING))
    }

    /**
     * Pausing interrupts a blocked write at once. No flush here: this runs on the control thread
     * while the playback thread's write may still be returning; release() after the join drops
     * whatever was queued anyway.
     */
    override fun stop() = track.pause()

    override fun release() = track.release()

    companion object {
        /** The sample rate and channel count were checked against docs/protocol.md §3.3 before this is called. */
        fun open(audio: AudioConfig): PcmOutput {
            val minBufferSize = AudioTrack.getMinBufferSize(audio.sampleRate, CHANNEL_MASK, ENCODING)
            val track = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(ENCODING)
                        .setSampleRate(audio.sampleRate)
                        .setChannelMask(CHANNEL_MASK)
                        .build(),
                )
                .setBufferSizeInBytes(audioTrackBufferBytes(minBufferSize))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
                .build()
            try {
                track.play()
            } catch (e: IllegalStateException) {
                track.release()
                throw e
            }
            return AudioTrackOutput(track)
        }

        const val ENCODING = AudioFormat.ENCODING_PCM_16BIT
        const val CHANNEL_MASK = AudioFormat.CHANNEL_OUT_STEREO
    }
}
