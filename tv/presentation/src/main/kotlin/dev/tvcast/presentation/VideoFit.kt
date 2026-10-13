package dev.tvcast.presentation

import dev.tvcast.domain.VideoSize

/** Where the picture goes on the screen, in pixels from the screen's top-left corner. */
data class FittedVideo(val left: Int, val top: Int, val width: Int, val height: Int)

/**
 * docs/protocol.md §4.7: [video] scaled to the largest size that fits a [screenWidth] by
 * [screenHeight] screen without changing its aspect ratio, centred; the rest stays black. A
 * fractional size rounds to the nearest pixel (half up); when the bars cannot be split evenly the
 * odd pixel goes after the picture. A [video] size that is not known yet fills the screen.
 */
fun fitVideo(video: VideoSize, screenWidth: Int, screenHeight: Int): FittedVideo {
    if (video.width <= 0 || video.height <= 0) return FittedVideo(0, 0, screenWidth, screenHeight)
    // Long products: a 4K side times another 4K side already passes Int.MAX_VALUE at 8K sizes.
    val wider = video.width.toLong() * screenHeight > video.height.toLong() * screenWidth
    val width = if (wider) screenWidth else scaled(screenHeight, video.width, video.height)
    val height = if (wider) scaled(screenWidth, video.height, video.width) else screenHeight
    return FittedVideo((screenWidth - width) / 2, (screenHeight - height) / 2, width, height)
}

/** [side] · [numerator] / [denominator], rounded half up. */
private fun scaled(side: Int, numerator: Int, denominator: Int): Int =
    ((2L * side * numerator + denominator) / (2L * denominator)).toInt()
