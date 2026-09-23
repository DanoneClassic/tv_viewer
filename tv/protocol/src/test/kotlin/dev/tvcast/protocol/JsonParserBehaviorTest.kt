package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import org.junit.jupiter.params.provider.ValueSource

/**
 * Thorough behaviour coverage for JsonParser beyond JsonCodecTest's basic
 * round trip: every literal/number form, whitespace placement around every
 * punctuation mark, and the malformed-input paths (mutation-hardening:
 * boundary pairs, both truth values of each condition).
 */
class JsonParserBehaviorTest {

    @ParameterizedTest
    @CsvSource(
        "0, 0",
        "-0, 0",
        "1, 1",
        "-1, -1",
        "42, 42",
        "4294967295, 4294967295",
        "-4294967295, -4294967295",
    )
    fun `parses integers, including negative and large values`(text: String, expected: Long) {
        val parsed = JsonParser.parse(text) as JsonValue.Num
        assertThat(parsed.toLongOrNull()).isEqualTo(expected)
    }

    @ParameterizedTest
    @ValueSource(strings = ["3.14", "-3.14", "0.5", "1e10", "1E10", "1e+10", "1e-10", "1.5e3", "2.5E-2"])
    fun `parses decimal and exponent number forms without throwing`(text: String) {
        val parsed = JsonParser.parse(text)
        assertThat(parsed).isInstanceOf(JsonValue.Num::class.java)
    }

    @Test
    fun `decimal and exponent digits are actually included in the numeric value`() {
        assertThat((JsonParser.parse("3.5") as JsonValue.Num).toIntOrNull()).isEqualTo(3)
        assertThat((JsonParser.parse("3.9") as JsonValue.Num).toIntOrNull()).isEqualTo(3)
        assertThat((JsonParser.parse("1e2") as JsonValue.Num).toIntOrNull()).isEqualTo(100)
        assertThat((JsonParser.parse("1e-2") as JsonValue.Num).toIntOrNull()).isEqualTo(0)
    }

    @Test
    fun `whitespace is allowed around every punctuation mark in an object and array`() {
        val text = "  {  \"a\"  :  1  ,  \"b\"  :  [  1  ,  2  ]  }  "
        val parsed = JsonParser.parse(text) as JsonValue.Obj
        assertThat(parsed["a"]).isEqualTo(JsonValue.Num("1"))
        assertThat(parsed["b"]).isEqualTo(JsonValue.Arr(listOf(JsonValue.Num("1"), JsonValue.Num("2"))))
    }

    @Test
    fun `tabs and newlines count as whitespace too`() {
        val text = "{\n\t\"a\"\n\t:\n\t1\n}"
        val parsed = JsonParser.parse(text) as JsonValue.Obj
        assertThat(parsed["a"]).isEqualTo(JsonValue.Num("1"))
    }

    @Test
    fun `empty object and empty array parse to empty collections`() {
        assertThat(JsonParser.parse("{}")).isEqualTo(JsonValue.Obj(emptyMap()))
        assertThat(JsonParser.parse("[]")).isEqualTo(JsonValue.Arr(emptyList()))
        assertThat(JsonParser.parse("{ }")).isEqualTo(JsonValue.Obj(emptyMap()))
        assertThat(JsonParser.parse("[ ]")).isEqualTo(JsonValue.Arr(emptyList()))
    }

    @Test
    fun `object preserves multiple keys in order and array preserves multiple items`() {
        val obj = JsonParser.parse("""{"a":1,"b":2,"c":3}""") as JsonValue.Obj
        assertThat(obj.entries.keys.toList()).isEqualTo(listOf("a", "b", "c"))

        val arr = JsonParser.parse("[1,2,3,4]") as JsonValue.Arr
        assertThat(arr.items).hasSize(4)
        assertThat(arr.items[3]).isEqualTo(JsonValue.Num("4"))
    }

    @Test
    fun `nested object and array round trip through the writer`() {
        val text = """{"a":{"b":[1,{"c":true},null]}}"""
        val parsed = JsonParser.parse(text)
        assertThat(JsonParser.parse(JsonWriter.write(parsed))).isEqualTo(parsed)
    }

    @ParameterizedTest
    @ValueSource(strings = [
        "",
        "not json at all",
        "{",
        "{\"a\":}",
        "{\"a\":1,}",
        "[",
        "[1,]",
        "[1 2]",
        "{\"a\" 1}",
        "tru",
        "flase",
        "nul",
        "\"unterminated",
        "\"bad escape \\x\"",
        "\"bad unicode \\u12\"",
        "-",
        "{\"a\":1} trailing",
    ])
    fun `throws JsonParseException on malformed input`(text: String) {
        assertThrows<JsonParseException> { JsonParser.parse(text) }
    }
}
