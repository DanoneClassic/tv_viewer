package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

class ConstantTimeTest {

    @ParameterizedTest(name = "[{0}] vs [{1}] -> {2}")
    @CsvSource(
        "'',            '',            true",
        "'01',          '01',          true",
        "'01 02 03',    '01 02 03',    true",
        "'01 02 03',    '01 02 04',    false",  // differs only in the last byte
        "'ff 02 03',    '01 02 03',    false",  // differs only in the first byte
        "'01 02 03',    '01 02',       false",  // longer than the other
        "'01 02',       '01 02 03',    false",  // shorter than the other (prefix)
        "'00',          '',            false",  // a zero byte is not the same as nothing
        "'',            '00',          false",
        "'80',          '00',          false",  // sign bit only
        "'01',          '00',          false",  // lowest bit only
    )
    fun `equal byte arrays compare equal and any difference compares unequal`(a: String, b: String, expected: Boolean) {
        assertThat(constantTimeEquals(bytes(a), bytes(b))).isEqualTo(expected)
    }

    private fun bytes(hex: String): ByteArray =
        hex.split(' ').filter { it.isNotEmpty() }.map { it.toInt(16).toByte() }.toByteArray()
}
