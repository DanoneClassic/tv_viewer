package dev.tvcast.domain

/**
 * Where the receiver writes the story of a session, one line per fact, for debugging a TV that
 * has no other window into it (adb logcat). Lines carry no timestamp: the sink adds its own.
 */
fun interface SessionLog {
    fun record(line: String)

    /** A line only worth reading when chasing a problem; sinks with levels write it below [record]. */
    fun debug(line: String) = record(line)

    /** A line about something going wrong; sinks with levels write it above [record]. */
    fun warn(line: String) = record(line)

    companion object {
        val Silent = SessionLog { }
    }
}
