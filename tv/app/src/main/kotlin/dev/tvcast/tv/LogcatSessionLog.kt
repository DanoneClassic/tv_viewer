package dev.tvcast.tv

import dev.tvcast.domain.SessionLog

/** Writes the session log to logcat: `adb logcat -s TvCast`. */
class LogcatSessionLog(private val write: (tag: String, line: String) -> Unit = { tag, line -> android.util.Log.i(tag, line) }) : SessionLog {
    override fun record(line: String) = write(TAG, line)

    companion object {
        const val TAG = "TvCast"
    }
}
