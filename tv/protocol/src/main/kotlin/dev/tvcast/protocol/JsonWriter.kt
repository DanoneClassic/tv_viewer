package dev.tvcast.protocol

/** Serializes a [JsonValue] back to compact JSON text (see JsonValue.kt for why this is hand-rolled). */
object JsonWriter {

    fun write(value: JsonValue): String {
        val sb = StringBuilder()
        writeValue(value, sb)
        return sb.toString()
    }

    private fun writeValue(value: JsonValue, sb: StringBuilder) {
        when (value) {
            is JsonValue.Null -> sb.append("null")
            is JsonValue.Bool -> sb.append(if (value.value) "true" else "false")
            is JsonValue.Num -> sb.append(value.raw)
            is JsonValue.Str -> writeString(value.value, sb)
            is JsonValue.Arr -> writeArray(value.items, sb)
            is JsonValue.Obj -> writeObject(value.entries, sb)
        }
    }

    private fun writeArray(items: List<JsonValue>, sb: StringBuilder) {
        sb.append('[')
        items.forEachIndexed { index, item ->
            if (index > 0) sb.append(',')
            writeValue(item, sb)
        }
        sb.append(']')
    }

    private fun writeObject(entries: Map<String, JsonValue>, sb: StringBuilder) {
        sb.append('{')
        entries.entries.forEachIndexed { index, (key, value) ->
            if (index > 0) sb.append(',')
            writeString(key, sb)
            sb.append(':')
            writeValue(value, sb)
        }
        sb.append('}')
    }

    private fun writeString(s: String, sb: StringBuilder) {
        sb.append('"')
        for (c in s) sb.append(escapedChar(c))
        sb.append('"')
    }

    private fun escapedChar(c: Char): String = when {
        c == '"' -> "\\\""
        c == '\\' -> "\\\\"
        c == '\n' -> "\\n"
        c == '\r' -> "\\r"
        c == '\t' -> "\\t"
        c.code < 0x20 -> "\\u%04x".format(c.code)
        else -> c.toString()
    }
}
