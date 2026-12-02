package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThatCode
import org.assertj.core.api.Assertions.assertThatIllegalStateException
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/**
 * AudioTrack.write reports a dead or broken track by returning a negative code (ERROR = -1,
 * ERROR_BAD_VALUE = -2, ERROR_INVALID_OPERATION = -3, ERROR_DEAD_OBJECT = -6) rather than
 * throwing. The playback loop only ends on an exception, so a negative result must become one,
 * or the loop would spin at audio priority.
 */
class AudioTrackWriteResultTest {

    @ParameterizedTest(name = "write returned {0}")
    @ValueSource(ints = [-1, -2, -3, -6])
    fun `a negative write result means the output is dead`(result: Int) {
        assertThatIllegalStateException().isThrownBy { checkAudioTrackWrite(result) }
    }

    @ParameterizedTest(name = "write returned {0}")
    @ValueSource(ints = [0, 1, 960])
    fun `a written byte count, even a short one after a pause, is fine`(result: Int) {
        assertThatCode { checkAudioTrackWrite(result) }.doesNotThrowAnyException()
    }
}
