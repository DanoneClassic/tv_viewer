package dev.tvcast.tv

import android.util.Log
import dev.tvcast.domain.SessionLog

enum class LogLevel { DEBUG, INFO, WARN }

/** Writes the session log to logcat: `adb logcat -s TvCast`. */
class LogcatSessionLog(private val write: (LogLevel, tag: String, line: String) -> Unit = ::toLogcat) : SessionLog {
    override fun record(line: String) = write(LogLevel.INFO, TAG, line)

    override fun debug(line: String) = write(LogLevel.DEBUG, TAG, line)

    override fun warn(line: String) = write(LogLevel.WARN, TAG, line)

    companion object {
        const val TAG = "TvCast"
    }
}

private fun toLogcat(level: LogLevel, tag: String, line: String) {
    when (level) {
        LogLevel.DEBUG -> Log.d(tag, line)
        LogLevel.INFO -> Log.i(tag, line)
        LogLevel.WARN -> Log.w(tag, line)
    }
}
