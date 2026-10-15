package dev.tvcast.presentation

import dev.tvcast.domain.VideoSize
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * docs/protocol.md §4.7: the picture keeps the stream's aspect ratio. It is fitted into the screen
 * and centred, with black bars where the ratios differ; never stretched, never cropped.
 */
class VideoFitTest {

    @ParameterizedTest(name = "{0}x{1} on {2}x{3} -> {6}x{7} at ({4}, {5})")
    @CsvSource(
        // 16:10 Mac on a 16:9 TV: bars left and right.
        "1920, 1200, 1920, 1080, 96, 0, 1728, 1080",
        // The field case: a 1920x1240 Mac stream.
        "1920, 1240, 1920, 1080, 124, 0, 1672, 1080",
        // 4:3: wider bars left and right.
        "1440, 1080, 1920, 1080, 240, 0, 1440, 1080",
        // 21:9: bars top and bottom.
        "2560, 1080, 1920, 1080, 0, 135, 1920, 810",
        // 16:9 stream on a 16:10 screen: bars top and bottom.
        "1920, 1080, 1920, 1200, 0, 60, 1920, 1080",
        // Same ratio: scaled to fill, no bars, up or down.
        "1280, 720, 1920, 1080, 0, 0, 1920, 1080",
        "3840, 2160, 3840, 2160, 0, 0, 3840, 2160",
        "3840, 2160, 1920, 1080, 0, 0, 1920, 1080",
    )
    fun `the picture is fitted and centred`(
        videoWidth: Int,
        videoHeight: Int,
        screenWidth: Int,
        screenHeight: Int,
        left: Int,
        top: Int,
        width: Int,
        height: Int,
    ) {
        assertThat(fitVideo(VideoSize(videoWidth, videoHeight), screenWidth, screenHeight))
            .isEqualTo(FittedVideo(left, top, width, height))
    }

    @ParameterizedTest(name = "{0}x{1} on {2}x{3} -> {6}x{7} at ({4}, {5})")
    @CsvSource(
        // 1366x768 is a hair wider than 16:9: 1079.47 rows, rounded to 1079; the odd row of bar goes below.
        "1366, 768, 1920, 1080, 0, 0, 1920, 1079",
        // Portrait: 607.5 columns round up to 608.
        "1080, 1920, 1920, 1080, 656, 0, 608, 1080",
        // Odd screen sizes put the odd pixel of bar after the picture.
        "1000, 1000, 1921, 1080, 420, 0, 1080, 1080",
        "1001, 1000, 1000, 1000, 0, 0, 1000, 999",
    )
    fun `fractional sizes round to the nearest pixel and the picture never leaves the screen`(
        videoWidth: Int,
        videoHeight: Int,
        screenWidth: Int,
        screenHeight: Int,
        left: Int,
        top: Int,
        width: Int,
        height: Int,
    ) {
        assertThat(fitVideo(VideoSize(videoWidth, videoHeight), screenWidth, screenHeight))
            .isEqualTo(FittedVideo(left, top, width, height))
    }

    @ParameterizedTest(name = "{0}x{1} -> the whole screen")
    @CsvSource("0, 1080", "1920, 0", "-1, 1080", "0, 0")
    fun `a size that is not known yet fills the screen`(videoWidth: Int, videoHeight: Int) {
        assertThat(fitVideo(VideoSize(videoWidth, videoHeight), 1920, 1080)).isEqualTo(FittedVideo(0, 0, 1920, 1080))
    }

    @Test
    fun `sizes whose products pass the Int range still fit`() {
        assertThat(fitVideo(VideoSize(60_000, 50_000), 50_000, 50_000)).isEqualTo(FittedVideo(0, 4_166, 50_000, 41_667))
    }
}
