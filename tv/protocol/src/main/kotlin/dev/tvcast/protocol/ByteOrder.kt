package dev.tvcast.protocol

/**
 * All multi-byte integers on the wire are big-endian (docs/protocol.md §0).
 * These helpers read/write the unsigned field widths used by both the media
 * header (§3.1) and the control frame length (§2.1) without needing an
 * unsigned integer type: the results are widened into a signed Kotlin type
 * that comfortably holds the unsigned range (u16 -> Int, u32 -> Long).
 */

internal fun readU16BE(bytes: ByteArray, offset: Int): Int =
    ((bytes[offset].toInt() and 0xFF) shl 8) or (bytes[offset + 1].toInt() and 0xFF)

internal fun readU32BE(bytes: ByteArray, offset: Int): Long {
    var value = 0L
    for (i in 0 until 4) {
        value = (value shl 8) or (bytes[offset + i].toLong() and 0xFF)
    }
    return value
}

internal fun putU16BE(bytes: ByteArray, offset: Int, value: Int) {
    bytes[offset] = ((value shr 8) and 0xFF).toByte()
    bytes[offset + 1] = (value and 0xFF).toByte()
}

internal fun putU32BE(bytes: ByteArray, offset: Int, value: Long) {
    bytes[offset] = ((value shr 24) and 0xFF).toByte()
    bytes[offset + 1] = ((value shr 16) and 0xFF).toByte()
    bytes[offset + 2] = ((value shr 8) and 0xFF).toByte()
    bytes[offset + 3] = (value and 0xFF).toByte()
}
