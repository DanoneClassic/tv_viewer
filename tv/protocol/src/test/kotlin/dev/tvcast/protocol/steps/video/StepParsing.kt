package dev.tvcast.protocol.steps.video

/** Parses `0,1,2` or `[10,11]` (and `[]`) from an Examples cell into numbers. */
internal fun parseLongList(cell: String): List<Long> =
    cell.trim().removePrefix("[").removeSuffix("]")
        .split(',')
        .map(String::trim)
        .filter(String::isNotEmpty)
        .map(String::toLong)

internal fun parseIntList(cell: String): List<Int> = parseLongList(cell).map(Long::toInt)
