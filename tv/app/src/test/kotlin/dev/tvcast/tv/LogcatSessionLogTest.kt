package dev.tvcast.tv

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class LogcatSessionLogTest {
    private val written = mutableListOf<Triple<LogLevel, String, String>>()
    private val log = LogcatSessionLog { level, tag, line -> written += Triple(level, tag, line) }

    @Test
    fun `lines go to logcat under the TvCast tag at info level`() {
        log.record("session: Advertising -> Handshaking")

        assertThat(written).containsExactly(Triple(LogLevel.INFO, "TvCast", "session: Advertising -> Handshaking"))
    }

    @Test
    fun `debug lines are written at debug level`() {
        log.debug("keyframe request: loss")

        assertThat(written).containsExactly(Triple(LogLevel.DEBUG, "TvCast", "keyframe request: loss"))
    }

    @Test
    fun `warnings are written at warn level`() {
        log.warn("decoder: declined frame")

        assertThat(written).containsExactly(Triple(LogLevel.WARN, "TvCast", "decoder: declined frame"))
    }
}
