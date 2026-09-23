package dev.tvcast.protocol

/** Raised by the `require*`/`optional*` accessors below on a missing or wrongly-typed field; callers map it to `bad_payload`. */
class JsonFieldException(message: String) : RuntimeException(message)

fun JsonValue.Obj.requireString(key: String): String =
    (this[key] as? JsonValue.Str)?.value ?: throw JsonFieldException("missing/invalid string field '$key'")

fun JsonValue.Obj.optionalString(key: String): String? = when (val v = this[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Str -> v.value
    else -> throw JsonFieldException("invalid string field '$key'")
}

fun JsonValue.Obj.requireInt(key: String): Int =
    (this[key] as? JsonValue.Num)?.toIntOrNull() ?: throw JsonFieldException("missing/invalid int field '$key'")

fun JsonValue.Obj.requireLong(key: String): Long =
    (this[key] as? JsonValue.Num)?.toLongOrNull() ?: throw JsonFieldException("missing/invalid long field '$key'")

fun JsonValue.Obj.requireBoolean(key: String): Boolean =
    (this[key] as? JsonValue.Bool)?.value ?: throw JsonFieldException("missing/invalid boolean field '$key'")

fun JsonValue.Obj.requireObject(key: String): JsonValue.Obj =
    (this[key] as? JsonValue.Obj) ?: throw JsonFieldException("missing/invalid object field '$key'")

fun JsonValue.Obj.optionalObject(key: String): JsonValue.Obj? = when (val v = this[key]) {
    null, JsonValue.Null -> null
    is JsonValue.Obj -> v
    else -> throw JsonFieldException("invalid object field '$key'")
}

fun JsonValue.Obj.requireStringArray(key: String): List<String> {
    val arr = (this[key] as? JsonValue.Arr) ?: throw JsonFieldException("missing/invalid array field '$key'")
    return arr.items.map { (it as? JsonValue.Str)?.value ?: throw JsonFieldException("invalid string in array '$key'") }
}
