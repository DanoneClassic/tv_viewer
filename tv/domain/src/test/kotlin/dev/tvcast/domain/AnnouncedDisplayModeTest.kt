package dev.tvcast.domain

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * T8.2: HELLO_ACK `display` and TXT `res` (docs/protocol.md §1, §2.2) announce the panel the TV
 * really has (its physical mode, also when the TV's UI runs at 1080p on a 4K panel), so the Mac
 * can size its stream for it, but never more than the TV's H.264 decoder can take: then the
 * largest smaller size with the panel's shape that it can.
 */
class AnnouncedDisplayModeTest {
    private val anything: (Int, Int) -> Boolean = { _, _ -> true }

    private fun upTo(maxWidth: Int, maxHeight: Int): (Int, Int) -> Boolean = { w, h -> w <= maxWidth && h <= maxHeight }

    @ParameterizedTest(name = "{0}x{1}@{2}")
    @CsvSource("1920, 1080, 60", "3840, 2160, 60", "3840, 2160, 50", "2560, 1600, 120", "1280, 720, 60")
    fun `a panel the decoder can fill is announced as it is`(width: Int, height: Int, refreshHz: Int) {
        val panel = DisplayMode(width, height, refreshHz)

        assertThat(announcedDisplayMode(panel, anything)).isEqualTo(panel)
    }

    @ParameterizedTest(name = "4K panel, decoder up to {0}x{1} -> {2}x{3}")
    @CsvSource("2560, 1440, 2560, 1440", "1920, 1080, 1920, 1080", "3000, 2000, 2560, 1440")
    fun `a 4K panel whose decoder cannot take 4K announces the largest standard size it can`(
        maxWidth: Int,
        maxHeight: Int,
        width: Int,
        height: Int,
    ) {
        val announced = announcedDisplayMode(DisplayMode(3840, 2160, 60), upTo(maxWidth, maxHeight))

        assertThat(announced).isEqualTo(DisplayMode(width, height, 60))
    }

    @Test
    fun `a smaller size keeps the panel's shape and the refresh rate`() {
        val announced = announcedDisplayMode(DisplayMode(2560, 1600, 120), upTo(1920, 1080))

        assertThat(announced).isEqualTo(DisplayMode(1728, 1080, 120))
    }

    @Test
    fun `a smaller width is rounded to an even number of pixels`() {
        val announced = announcedDisplayMode(DisplayMode(2560, 1080, 60), upTo(1920, 1080))

        // 720 · 2560 / 1080 = 1706.7; the stream needs even sizes (docs/protocol.md §5.3).
        assertThat(announced).isEqualTo(DisplayMode(1706, 720, 60))
    }

    @Test
    fun `a decoder that takes none of the sizes gets the smallest one`() {
        val announced = announcedDisplayMode(DisplayMode(3840, 2160, 60)) { _, _ -> false }

        assertThat(announced).isEqualTo(DisplayMode(1280, 720, 60))
    }

    @Test
    fun `a panel no larger than the smallest size is announced as it is, whatever the decoder says`() {
        val announced = announcedDisplayMode(DisplayMode(1280, 720, 60)) { _, _ -> false }

        assertThat(announced).isEqualTo(DisplayMode(1280, 720, 60))
    }

    @ParameterizedTest(name = "{0}x{1}@{2} -> 1920x1080@60")
    @CsvSource("0, 0, 60", "0, 1080, 60", "1920, 0, 60", "-1, -1, 0")
    fun `a panel that reports no size is announced as 1080p60`(width: Int, height: Int, refreshHz: Int) {
        assertThat(announcedDisplayMode(DisplayMode(width, height, refreshHz), anything)).isEqualTo(DisplayMode(1920, 1080, 60))
    }

    @ParameterizedTest(name = "refresh {0} -> 60")
    @CsvSource("0", "-1")
    fun `a panel that reports no refresh rate is announced at 60 Hz`(refreshHz: Int) {
        assertThat(announcedDisplayMode(DisplayMode(3840, 2160, refreshHz), anything)).isEqualTo(DisplayMode(3840, 2160, 60))
    }
}
