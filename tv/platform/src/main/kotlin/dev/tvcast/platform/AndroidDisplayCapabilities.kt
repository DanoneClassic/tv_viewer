package dev.tvcast.platform

import android.hardware.display.DisplayManager
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.view.Display
import dev.tvcast.domain.DisplayMode
import kotlin.math.roundToInt

/**
 * The default display's current mode as the panel runs it: Display.Mode's physical size, which is
 * the panel's even when the TV draws its UI at 1080p on a 4K panel. A 0x0 mode when there is no
 * display to ask; announcedDisplayMode decides what that means.
 */
fun panelDisplayMode(displays: DisplayManager?): DisplayMode {
    val mode = displays?.getDisplay(Display.DEFAULT_DISPLAY)?.mode ?: return DisplayMode(0, 0, 0)
    return DisplayMode(mode.physicalWidth, mode.physicalHeight, mode.refreshRate.roundToInt())
}

/**
 * Whether this device's H.264 decoder takes a stream of a given size. Only hardware decoders count
 * when there are any (a software decoder that "supports" 4K cannot keep up with it); a device that
 * lists no H.264 decoder at all is not second-guessed.
 */
fun avcDecoderTakes(): (width: Int, height: Int) -> Boolean {
    val decoders = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
        .filter { !it.isEncoder && it.supportedTypes.any { type -> type.equals(AVC, ignoreCase = true) } }
    val preferred = decoders.filterNot(::isSoftware).ifEmpty { decoders }
    if (preferred.isEmpty()) return { _, _ -> true }
    val capabilities = preferred.mapNotNull { runCatching { it.getCapabilitiesForType(AVC).videoCapabilities }.getOrNull() }
    return { width, height -> capabilities.any { it.isSizeSupported(width, height) } }
}

private const val AVC = MediaFormat.MIMETYPE_VIDEO_AVC

private fun isSoftware(info: MediaCodecInfo): Boolean =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        info.isSoftwareOnly
    } else {
        info.name.startsWith("OMX.google.") || info.name.startsWith("c2.android.")
    }
