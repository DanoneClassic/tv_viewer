package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.VideoConfig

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

    private fun SessionState.label(): String = this::class.simpleName ?: "Unknown"

    private fun video(v: VideoConfig): String = "video=${v.codec} ${v.width}x${v.height}@${v.fps}fps ${v.bitrate / BITS_PER_KILOBIT}kbps"

    private fun audio(a: AudioConfig?): String = a?.let { "${it.codec} ${it.sampleRate}Hz ${it.channels}ch" } ?: "none"

    private const val BITS_PER_KILOBIT = 1000
}
