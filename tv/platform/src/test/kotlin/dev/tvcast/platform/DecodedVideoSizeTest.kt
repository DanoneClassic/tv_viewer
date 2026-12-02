package dev.tvcast.platform

import dev.tvcast.domain.VideoSize
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * The size of the picture the decoder shows (T8.2), from its output format. Decoders pad their
 * buffers to whole macroblocks (1240 rows become 1248) and say which part is the picture with an
 * inclusive crop rectangle; the padding must not count, or the picture is squeezed.
 */
class DecodedVideoSizeTest {

    @Test
    fun `without a crop rectangle the picture is the whole buffer`() {
        assertThat(DecodedFormat(1920, 1240, crop = null).visibleSize()).isEqualTo(VideoSize(1920, 1240))
    }

    @ParameterizedTest(name = "{0}x{1} cropped to ({2}, {3})..({4}, {5}) -> {6}x{7}")
    @CsvSource(
        "1920, 1248, 0, 0, 1919, 1239, 1920, 1240",
        "1920, 1088, 0, 0, 1919, 1079, 1920, 1080",
        "1936, 1100, 8, 10, 1927, 1089, 1920, 1080",
        "1920, 1080, 0, 0, 1919, 1079, 1920, 1080",
    )
    fun `a crop rectangle is the picture, its bounds inclusive`(
        width: Int,
        height: Int,
        left: Int,
        top: Int,
        right: Int,
        bottom: Int,
        visibleWidth: Int,
        visibleHeight: Int,
    ) {
        val format = DecodedFormat(width, height, CropRect(left, top, right, bottom))

        assertThat(format.visibleSize()).isEqualTo(VideoSize(visibleWidth, visibleHeight))
    }

    @ParameterizedTest(name = "crop ({0}, {1})..({2}, {3}) is ignored")
    @CsvSource("10, 0, 9, 1079", "0, 10, 1919, 9", "100, 0, 50, 1079")
    fun `a crop rectangle with no area is ignored`(left: Int, top: Int, right: Int, bottom: Int) {
        val format = DecodedFormat(1920, 1080, CropRect(left, top, right, bottom))

        assertThat(format.visibleSize()).isEqualTo(VideoSize(1920, 1080))
    }
}
