package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

/**
 * Thorough behaviour coverage for the JsonValue.Obj accessor extensions
 * (JsonAccessors.kt): the success path, the missing-key path and the
 * wrong-type path for each one (mutation-hardening: both truth values of
 * every condition).
 */
class JsonAccessorsBehaviorTest {

    private val obj = JsonParser.parse(
        """{"str":"x","int":1,"long":4294967295,"bool":true,"boolFalse":false,"obj":{"n":1},"arr":["a","b"],"explicitNull":null}""",
    ) as JsonValue.Obj

    @Test
    fun `requireString returns the value or throws when missing or wrong type`() {
        assertThat(obj.requireString("str")).isEqualTo("x")
        assertThrows<JsonFieldException> { obj.requireString("missing") }
        assertThrows<JsonFieldException> { obj.requireString("int") }
    }

    @Test
    fun `optionalString returns the value, null for a missing key, null for an explicit null, and throws on wrong type`() {
        assertThat(obj.optionalString("str")).isEqualTo("x")
        assertThat(obj.optionalString("missing")).isNull()
        assertThat(obj.optionalString("explicitNull")).isNull()
        assertThrows<JsonFieldException> { obj.optionalString("int") }
    }

    @Test
    fun `requireInt returns the value or throws when missing or wrong type`() {
        assertThat(obj.requireInt("int")).isEqualTo(1)
        assertThrows<JsonFieldException> { obj.requireInt("missing") }
        assertThrows<JsonFieldException> { obj.requireInt("str") }
    }

    @Test
    fun `requireLong returns the value or throws when missing or wrong type`() {
        assertThat(obj.requireLong("long")).isEqualTo(4294967295L)
        assertThrows<JsonFieldException> { obj.requireLong("missing") }
        assertThrows<JsonFieldException> { obj.requireLong("str") }
    }

    @Test
    fun `requireBoolean returns true, returns false, and throws when missing or wrong type`() {
        assertThat(obj.requireBoolean("bool")).isTrue()
        assertThat(obj.requireBoolean("boolFalse")).isFalse()
        assertThrows<JsonFieldException> { obj.requireBoolean("missing") }
        assertThrows<JsonFieldException> { obj.requireBoolean("str") }
    }

    @Test
    fun `requireObject returns the object or throws when missing or wrong type`() {
        assertThat(obj.requireObject("obj")).isEqualTo(JsonValue.Obj(mapOf("n" to JsonValue.Num("1"))))
        assertThrows<JsonFieldException> { obj.requireObject("missing") }
        assertThrows<JsonFieldException> { obj.requireObject("str") }
    }

    @Test
    fun `optionalObject returns the object, null for missing or explicit null, and throws on wrong type`() {
        assertThat(obj.optionalObject("obj")).isEqualTo(JsonValue.Obj(mapOf("n" to JsonValue.Num("1"))))
        assertThat(obj.optionalObject("missing")).isNull()
        assertThat(obj.optionalObject("explicitNull")).isNull()
        assertThrows<JsonFieldException> { obj.optionalObject("str") }
    }

    @Test
    fun `requireStringArray returns the list or throws when missing, wrong type, or containing a non-string`() {
        assertThat(obj.requireStringArray("arr")).isEqualTo(listOf("a", "b"))
        assertThrows<JsonFieldException> { obj.requireStringArray("missing") }
        assertThrows<JsonFieldException> { obj.requireStringArray("str") }
        val mixed = (JsonParser.parse("""{"m":["a",1]}""") as JsonValue.Obj)
        assertThrows<JsonFieldException> { mixed.requireStringArray("m") }
    }

    @Test
    fun `JsonValue Obj get returns null for an absent key`() {
        assertThat(obj["nope"]).isNull()
    }

    @Test
    fun `Num toIntOrNull and toLongOrNull return null for a non-numeric raw string`() {
        val notANumber = JsonValue.Num("not-a-number")
        assertThat(notANumber.toIntOrNull()).isNull()
        assertThat(notANumber.toLongOrNull()).isNull()
    }
}
