package dev.tvcast.tv

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class LogcatSessionLogTest {

    @Test
    fun `lines go to logcat under the TvCast tag at info level`() {
        val written = mutableListOf<Pair<String, String>>()
        val log = LogcatSessionLog { tag, line -> written += tag to line }

        log.record("session: Advertising -> Handshaking")

        assertThat(written).containsExactly("TvCast" to "session: Advertising -> Handshaking")
    }
}
