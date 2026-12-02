package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * The AudioTrack's own buffer: as small as the device allows (every byte of it is latency), but
 * never under two 5 ms packets (1920 bytes), so one late wake-up of the playback thread does not
 * starve the device. AudioTrack.getMinBufferSize reports errors as values ≤ 0.
 */
class AudioTrackBufferSizeTest {

    @ParameterizedTest(name = "min buffer {0} -> {1} bytes")
    @CsvSource(
        "-2, 1920",
        "-1, 1920",
        "0, 1920",
        "512, 1920",
        "1919, 1920",
        "1920, 1920",
        "1921, 1921",
        "3840, 3840",
    )
    fun `the track buffer is the device minimum, but at least two packets`(minBufferSize: Int, expected: Int) {
        assertThat(audioTrackBufferBytes(minBufferSize)).isEqualTo(expected)
    }
}
