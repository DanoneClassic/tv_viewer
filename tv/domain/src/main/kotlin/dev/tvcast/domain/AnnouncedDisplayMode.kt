package dev.tvcast.domain

/** What is announced when the panel says nothing usable about itself. */
private val FALLBACK = DisplayMode(1920, 1080, 60)

/** The smaller standard heights tried, largest first, when the decoder cannot take the panel's own size. */
private val STEP_DOWN_HEIGHTS = listOf(2160, 1440, 1080, 720)

/**
 * What HELLO_ACK `display` and TXT `res` announce (T8.2, docs/protocol.md §1, §2.2): the [panel]'s
 * physical mode, so the sender sizes its stream for the screen it ends up on, unless the H.264
 * decoder cannot take a stream that size ([canDecode] says, by width and height). Then it is the
 * largest of the standard heights below the panel's, with the panel's shape and an even width,
 * that it can; the smallest of them when it can take none. The refresh rate is the panel's.
 *
 * A panel that reports no size is announced as 1080p, one with no refresh rate at 60 Hz.
 */
fun announcedDisplayMode(panel: DisplayMode, canDecode: (width: Int, height: Int) -> Boolean): DisplayMode {
    if (panel.width <= 0 || panel.height <= 0) return FALLBACK
    val refreshHz = if (panel.refreshHz > 0) panel.refreshHz else FALLBACK.refreshHz
    val candidates = listOf(panel.copy(refreshHz = refreshHz)) +
        STEP_DOWN_HEIGHTS.filter { it < panel.height }.map { DisplayMode(evenWidth(panel, it), it, refreshHz) }
    return candidates.firstOrNull { canDecode(it.width, it.height) } ?: candidates.last()
}

/** The width of a [height]-row picture with [panel]'s shape, rounded to the nearest even number. */
private fun evenWidth(panel: DisplayMode, height: Int): Int =
    ((height.toLong() * panel.width + panel.height) / (2L * panel.height) * 2).toInt()
