package dev.tvcast.domain

/**
 * Where the receiver writes the story of a session, one line per fact, for debugging a TV that
 * has no other window into it (adb logcat). Lines carry no timestamp: the sink adds its own.
 */
fun interface SessionLog {
    fun record(line: String)

    companion object {
        val Silent = SessionLog { }
    }
}
