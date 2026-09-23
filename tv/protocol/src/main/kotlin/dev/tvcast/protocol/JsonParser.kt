package dev.tvcast.protocol

class JsonParseException(message: String) : RuntimeException(message)

/** Recursive-descent JSON parser producing a [JsonValue] (see JsonValue.kt for why this is hand-rolled). */
object JsonParser {

    fun parse(text: String): JsonValue {
        val p = Cursor(text)
        val value = p.parseValue()
        p.skipWhitespace()
        if (!p.isAtEnd()) throw JsonParseException("Unexpected trailing content at ${p.pos}")
        return value
    }

    private val SIMPLE_ESCAPES = mapOf(
        '"' to '"', '\\' to '\\', '/' to '/',
        'b' to '\b', 'f' to '\u000C', 'n' to '\n', 'r' to '\r', 't' to '\t',
    )

    private class Cursor(val text: String) {
        var pos = 0

        fun isAtEnd() = pos >= text.length
        fun peek(): Char {
            if (isAtEnd()) throw JsonParseException("Unexpected end of input")
            return text[pos]
        }

        fun skipWhitespace() {
            while (!isAtEnd() && text[pos].isWhitespace()) pos++
        }

        fun expect(c: Char) {
            if (isAtEnd() || text[pos] != c) throw JsonParseException("Expected '$c' at $pos")
            pos++
        }

        fun parseValue(): JsonValue {
            skipWhitespace()
            return when (peek()) {
                '{' -> parseObject()
                '[' -> parseArray()
                '"' -> JsonValue.Str(parseStringLiteral())
                't', 'f' -> parseBoolean()
                'n' -> parseNull()
                else -> parseNumber()
            }
        }

        fun parseObject(): JsonValue.Obj {
            expect('{')
            val entries = LinkedHashMap<String, JsonValue>()
            skipWhitespace()
            if (!isAtEnd() && peek() == '}') {
                pos++
                return JsonValue.Obj(entries)
            }
            while (true) {
                skipWhitespace()
                val key = parseStringLiteral()
                skipWhitespace()
                expect(':')
                entries[key] = parseValue()
                skipWhitespace()
                if (!isAtEnd() && peek() == ',') {
                    pos++
                    continue
                }
                break
            }
            skipWhitespace()
            expect('}')
            return JsonValue.Obj(entries)
        }

        fun parseArray(): JsonValue.Arr {
            expect('[')
            val items = mutableListOf<JsonValue>()
            skipWhitespace()
            if (!isAtEnd() && peek() == ']') {
                pos++
                return JsonValue.Arr(items)
            }
            while (true) {
                items += parseValue()
                skipWhitespace()
                if (!isAtEnd() && peek() == ',') {
                    pos++
                    continue
                }
                break
            }
            skipWhitespace()
            expect(']')
            return JsonValue.Arr(items)
        }

        fun parseStringLiteral(): String {
            expect('"')
            val sb = StringBuilder()
            while (true) {
                if (isAtEnd()) throw JsonParseException("Unterminated string")
                val c = text[pos++]
                when (c) {
                    '"' -> return sb.toString()
                    '\\' -> sb.append(parseEscape())
                    else -> sb.append(c)
                }
            }
        }

        fun parseEscape(): Char {
            if (isAtEnd()) throw JsonParseException("Unterminated escape")
            val e = text[pos++]
            if (e == 'u') return parseUnicodeEscape()
            return SIMPLE_ESCAPES[e] ?: throw JsonParseException("Invalid escape '\\$e'")
        }

        fun parseUnicodeEscape(): Char {
            if (pos + 4 > text.length) throw JsonParseException("Invalid unicode escape at $pos")
            val hex = text.substring(pos, pos + 4)
            val code = hex.toIntOrNull(16) ?: throw JsonParseException("Invalid unicode escape '\\u$hex'")
            pos += 4
            return code.toChar()
        }

        fun parseBoolean(): JsonValue.Bool = when {
            text.startsWith("true", pos) -> { pos += 4; JsonValue.Bool(true) }
            text.startsWith("false", pos) -> { pos += 5; JsonValue.Bool(false) }
            else -> throw JsonParseException("Invalid literal at $pos")
        }

        fun parseNull(): JsonValue {
            if (!text.startsWith("null", pos)) throw JsonParseException("Invalid literal at $pos")
            pos += 4
            return JsonValue.Null
        }

        fun parseNumber(): JsonValue.Num {
            val start = pos
            consumeSign()
            if (isAtEnd() || !peek().isDigit()) throw JsonParseException("Invalid number at $pos")
            consumeDigits()
            consumeFraction()
            consumeExponent()
            return JsonValue.Num(text.substring(start, pos))
        }

        private fun consumeSign() {
            if (!isAtEnd() && peek() == '-') pos++
        }

        private fun consumeFraction() {
            if (isAtEnd() || peek() != '.') return
            pos++
            consumeDigits()
        }

        private fun consumeExponent() {
            if (isAtEnd() || (peek() != 'e' && peek() != 'E')) return
            pos++
            if (!isAtEnd() && (peek() == '+' || peek() == '-')) pos++
            consumeDigits()
        }

        private fun consumeDigits() {
            while (!isAtEnd() && peek().isDigit()) pos++
        }
    }
}
