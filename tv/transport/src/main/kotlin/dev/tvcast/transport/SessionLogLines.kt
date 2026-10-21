package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport

/** The text of the session log (see [dev.tvcast.domain.SessionLog]); kept apart from the server so the format is one place. */
internal object SessionLogLines {
    /** A line when the kind of state changed (data-only updates such as heartbeats are not news), else null. */
    fun transition(from: SessionState, to: SessionState): String? =
        if (from::class == to::class) null else "session: ${from.label()} -> ${to.label()}"

    /** A line for the events that carry or end a stream configuration, else null. */
    fun stream(event: SessionEvent): String? = when (event) {
        is SessionEvent.StreamStartReceived ->
            "stream start: ${video(event.config.video)} audio=${audio(event.config.audio)}"
        is SessionEvent.StreamReconfigureReceived -> "stream reconfigure: ${video(event.video)}"
        SessionEvent.StreamStopReceived -> "stream stop"
        else -> null
    }

    /** The once-per-period health line; rates are over the measurement window and 0 when it has no length. */
    fun report(report: VideoReport, m: VideoMeasurements): String =
        "report: rx=${report.received} lost=${report.lost} late=${report.lateFrames} jitter=${m.jitterMs}ms " +
            "decode=${m.decodeMs}ms fps=${perWindow(m.renderedFrames * MILLIS_PER_SECOND, m)} " +
            "kbps=${perWindow(m.bytes * BITS_PER_BYTE, m)} stalls=${m.stalls} maxGap=${m.maxFrameGapMs}ms"

    /** [total] over the window: the unit scaling (per second, per millisecond) is in the caller's [total]. */
    private fun perWindow(total: Long, m: VideoMeasurements): Long = if (m.windowMs > 0) total / m.windowMs else 0

    private fun SessionState.label(): String = this::class.simpleName ?: "Unknown"

    private fun video(v: VideoConfig): String = "video=${v.codec} ${v.width}x${v.height}@${v.fps}fps ${v.bitrate / BITS_PER_KILOBIT}kbps"

    private fun audio(a: AudioConfig?): String = a?.let { "${it.codec} ${it.sampleRate}Hz ${it.channels}ch" } ?: "none"

    private const val BITS_PER_KILOBIT = 1000
    private const val BITS_PER_BYTE = 8L
    private const val MILLIS_PER_SECOND = 1000L
}
