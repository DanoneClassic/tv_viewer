package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** Thorough behaviour coverage for JsonWriter's escaping and structural output. */
class JsonWriterBehaviorTest {

    @Test
    fun `writes each JSON value kind with the expected literal syntax`() {
        assertThat(JsonWriter.write(JsonValue.Null)).isEqualTo("null")
        assertThat(JsonWriter.write(JsonValue.Bool(true))).isEqualTo("true")
        assertThat(JsonWriter.write(JsonValue.Bool(false))).isEqualTo("false")
        assertThat(JsonWriter.write(JsonValue.Num("42"))).isEqualTo("42")
        assertThat(JsonWriter.write(JsonValue.Str("x"))).isEqualTo("\"x\"")
    }

    @Test
    fun `writes an empty object and an empty array without a trailing comma`() {
        assertThat(JsonWriter.write(JsonValue.Obj(emptyMap()))).isEqualTo("{}")
        assertThat(JsonWriter.write(JsonValue.Arr(emptyList()))).isEqualTo("[]")
    }

    @Test
    fun `separates multiple object entries and array items with a single comma, no trailing comma`() {
        val obj = JsonValue.Obj(linkedMapOf("a" to JsonValue.Num("1"), "b" to JsonValue.Num("2"), "c" to JsonValue.Num("3")))
        assertThat(JsonWriter.write(obj)).isEqualTo("""{"a":1,"b":2,"c":3}""")

        val arr = JsonValue.Arr(listOf(JsonValue.Num("1"), JsonValue.Num("2"), JsonValue.Num("3")))
        assertThat(JsonWriter.write(arr)).isEqualTo("[1,2,3]")
    }

    @Test
    fun `escapes quote, backslash, and the standard control character shorthands`() {
        assertThat(JsonWriter.write(JsonValue.Str("a\"b"))).isEqualTo("\"a\\\"b\"")
        assertThat(JsonWriter.write(JsonValue.Str("a\\b"))).isEqualTo("\"a\\\\b\"")
        assertThat(JsonWriter.write(JsonValue.Str("a\nb"))).isEqualTo("\"a\\nb\"")
        assertThat(JsonWriter.write(JsonValue.Str("a\rb"))).isEqualTo("\"a\\rb\"")
        assertThat(JsonWriter.write(JsonValue.Str("a\tb"))).isEqualTo("\"a\\tb\"")
    }

    @Test
    fun `escapes other control characters as a unicode escape but leaves printable characters alone`() {
        assertThat(JsonWriter.write(JsonValue.Str("\u0001"))).isEqualTo("\"\\u0001\"")
        assertThat(JsonWriter.write(JsonValue.Str("a b"))).isEqualTo("\"a b\"")
        assertThat(JsonWriter.write(JsonValue.Str("Гостиная"))).isEqualTo("\"Гостиная\"")
    }

    @Test
    fun `written output parses back to an equal value for strings needing every escape`() {
        val original = JsonValue.Str("quote\"backslash\\newline\ntab\t\u0002end")
        val reparsed = JsonParser.parse(JsonWriter.write(original))
        assertThat(reparsed).isEqualTo(original)
    }
}
