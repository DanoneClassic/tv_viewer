package dev.tvcast.domain.support

/**
 * A deliberately tiny JSON reader for the golden vectors in specs/vectors/.
 * :domain has no JSON dependency (and must not get one in main); tests only need
 * objects, arrays, strings, numbers, booleans and null.
 */
object MiniJson {
    fun parse(text: String): Any? = Reader(text).run { value().also { skipWs(); check(pos == s.length) { "trailing data at $pos" } } }

    private class Reader(val s: String) {
        var pos = 0

        fun value(): Any? {
            skipWs()
            return when (val c = s[pos]) {
                '{' -> obj()
                '[' -> arr()
                '"' -> str()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", null)
                else -> if (c == '-' || c.isDigit()) num() else error("unexpected '$c' at $pos")
            }
        }

        fun obj(): Map<String, Any?> {
            val out = LinkedHashMap<String, Any?>()
            pos++
            skipWs()
            if (s[pos] == '}') { pos++; return out }
            while (true) {
                skipWs()
                val key = str()
                skipWs(); expect(':')
                out[key] = value()
                skipWs()
                if (s[pos] == ',') { pos++; continue }
                expect('}')
                return out
            }
        }

        fun arr(): List<Any?> {
            val out = ArrayList<Any?>()
            pos++
            skipWs()
            if (s[pos] == ']') { pos++; return out }
            while (true) {
                out += value()
                skipWs()
                if (s[pos] == ',') { pos++; continue }
                expect(']')
                return out
            }
        }

        fun str(): String {
            expect('"')
            val sb = StringBuilder()
            while (true) {
                val c = s[pos++]
                when (c) {
                    '"' -> return sb.toString()
                    '\\' -> sb.append(escape())
                    else -> sb.append(c)
                }
            }
        }

        private fun escape(): Char = when (val e = s[pos++]) {
            'n' -> '\n'; 't' -> '\t'; 'r' -> '\r'; 'b' -> '\b'; 'f' -> '\u000c'
            'u' -> s.substring(pos, pos + 4).toInt(16).toChar().also { pos += 4 }
            else -> e
        }

        fun num(): Number {
            val start = pos
            while (pos < s.length && (s[pos].isDigit() || s[pos] in "+-.eE")) pos++
            val t = s.substring(start, pos)
            return if (t.any { it in ".eE" }) t.toDouble() else t.toLong()
        }

        fun literal(word: String, v: Any?): Any? {
            check(s.startsWith(word, pos)) { "bad literal at $pos" }
            pos += word.length
            return v
        }

        fun expect(c: Char) {
            check(s[pos] == c) { "expected '$c' at $pos but was '${s[pos]}'" }
            pos++
        }

        fun skipWs() {
            while (pos < s.length && s[pos].isWhitespace()) pos++
        }
    }
}
