package dev.tvcast.protocol

/**
 * A minimal JSON value model, used instead of a third-party JSON library.
 * `tools/archlint/layers.toml`'s `protocol` layer rule only allows
 * `kotlin.*`/`java.nio.*`/`java.util.*` imports (see docs/architecture.md:
 * protocol is "pure", no dependency beyond the language/stdlib), so
 * `:protocol`'s control-channel JSON (docs/protocol.md §2.1-2.2) is parsed
 * and written by hand in this file plus JsonParser.kt/JsonWriter.kt/
 * JsonAccessors.kt.
 */
sealed class JsonValue {
    data object Null : JsonValue()
    data class Bool(val value: Boolean) : JsonValue()

    /** Keeps the original numeric literal text; see [toIntOrNull]/[toLongOrNull] for typed access. */
    data class Num(val raw: String) : JsonValue() {
        fun toIntOrNull(): Int? = raw.toDoubleOrNull()?.toInt()
        fun toLongOrNull(): Long? = raw.toDoubleOrNull()?.toLong()
    }

    data class Str(val value: String) : JsonValue()
    data class Arr(val items: List<JsonValue>) : JsonValue()

    data class Obj(val entries: Map<String, JsonValue>) : JsonValue() {
        operator fun get(key: String): JsonValue? = entries[key]
    }
}

fun jsonOf(value: Int): JsonValue = JsonValue.Num(value.toString())
fun jsonOf(value: Long): JsonValue = JsonValue.Num(value.toString())
fun jsonOf(value: Boolean): JsonValue = JsonValue.Bool(value)
fun jsonOf(value: String): JsonValue = JsonValue.Str(value)
fun jsonOfNullable(value: String?): JsonValue = if (value == null) JsonValue.Null else JsonValue.Str(value)
fun jsonArrayOfStrings(items: List<String>): JsonValue.Arr = JsonValue.Arr(items.map { JsonValue.Str(it) })
fun jsonObjOf(vararg pairs: Pair<String, JsonValue>): JsonValue.Obj = JsonValue.Obj(linkedMapOf(*pairs))
