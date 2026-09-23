package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Behaviour test for the hand-rolled JSON model (JsonValue.kt/JsonParser.kt/
 * JsonWriter.kt/JsonAccessors.kt), written before those parser/writer types
 * exist (tools/archlint's protocol layer rule forbids a JSON library
 * dependency here, so :protocol can't reuse kotlinx-serialization the way
 * the test-only vector loader does).
 */
class JsonCodecTest {

    @Test
    fun `parses and writes back an object with every JSON value kind`() {
        val text = """{"a":1,"b":true,"c":null,"d":"x","e":[1,2,3],"f":{"g":2}}"""

        val parsed = JsonParser.parse(text)

        check(parsed is JsonValue.Obj)
        assertThat(parsed.entries["a"]).isEqualTo(JsonValue.Num("1"))
        assertThat(parsed.entries["b"]).isEqualTo(JsonValue.Bool(true))
        assertThat(parsed.entries["c"]).isEqualTo(JsonValue.Null)
        assertThat(parsed.entries["d"]).isEqualTo(JsonValue.Str("x"))
        assertThat(parsed.entries["e"]).isEqualTo(JsonValue.Arr(listOf(JsonValue.Num("1"), JsonValue.Num("2"), JsonValue.Num("3"))))
        assertThat(parsed.entries["f"]).isEqualTo(JsonValue.Obj(mapOf("g" to JsonValue.Num("2"))))

        val written = JsonWriter.write(parsed)
        val reparsed = JsonParser.parse(written)
        assertThat(reparsed).isEqualTo(parsed)
    }

    @Test
    fun `decodes standard string escapes and unicode escapes`() {
        val parsed = JsonParser.parse(""""line1\nline2\t\"quoted\"A"""")
        assertThat(parsed).isEqualTo(JsonValue.Str("line1\nline2\t\"quoted\"A"))
    }

    @Test
    fun `throws JsonParseException on malformed input`() {
        org.junit.jupiter.api.assertThrows<JsonParseException> { JsonParser.parse("not json at all") }
        org.junit.jupiter.api.assertThrows<JsonParseException> { JsonParser.parse("{\"a\":}") }
        org.junit.jupiter.api.assertThrows<JsonParseException> { JsonParser.parse("") }
    }

    @Test
    fun `accessors require the declared type and throw JsonFieldException otherwise`() {
        val obj = JsonParser.parse("""{"n":"not a number"}""") as JsonValue.Obj

        org.junit.jupiter.api.assertThrows<JsonFieldException> { obj.requireInt("n") }
        org.junit.jupiter.api.assertThrows<JsonFieldException> { obj.requireInt("missing") }
        assertThat(obj.optionalString("missing")).isNull()
    }
}
