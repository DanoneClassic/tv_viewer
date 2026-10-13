package dev.tvcast.platform

import dev.tvcast.domain.VideoSize

/** A decoder's crop rectangle (MediaFormat `crop-left` … `crop-bottom`): bounds inclusive. */
data class CropRect(val left: Int, val top: Int, val right: Int, val bottom: Int)

/** What a decoder's output format says about its pictures: the buffer size and, when it has one, the crop rectangle. */
data class DecodedFormat(val width: Int, val height: Int, val crop: CropRect?) {
    /** The part of the buffer that is the picture: the crop rectangle, unless there is none or it has no area. */
    fun visibleSize(): VideoSize {
        val cropped = crop?.let { VideoSize(it.right - it.left + 1, it.bottom - it.top + 1) }
        return if (cropped != null && cropped.width > 0 && cropped.height > 0) cropped else VideoSize(width, height)
    }
}
