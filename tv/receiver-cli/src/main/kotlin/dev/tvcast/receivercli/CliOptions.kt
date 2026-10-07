package dev.tvcast.receivercli

/**
 * Command line of the fake TV. [pin] is a test-only override: production receivers always draw
 * the PIN from a CSPRNG, but an interop test on another machine process has no screen to read it from.
 */
data class CliOptions(
    val port: Int = 0,
    val pin: String? = null,
    val deviceId: String = "tv-cli",
    val deviceName: String = "TV Cast CLI",
) {
    companion object {
        private val PIN_FORMAT = Regex("[0-9]{4}")
        private val PORTS = 0..65535

        /** @throws IllegalArgumentException naming the offending flag. */
        fun parse(args: List<String>): CliOptions {
            require(args.size % 2 == 0) { "${args.last()} needs a value" }
            return args.chunked(2).fold(CliOptions()) { options, (flag, value) -> options.with(flag, value) }
        }

        private fun CliOptions.with(flag: String, value: String): CliOptions = when (flag) {
            "--port" -> copy(port = value.toIntOrNull()?.takeIf { it in PORTS } ?: bad(flag, "a port from 0 to 65535"))
            "--pin" -> copy(pin = value.takeIf { PIN_FORMAT.matches(it) } ?: bad(flag, "four digits"))
            "--device-id" -> copy(deviceId = value)
            "--device-name" -> copy(deviceName = value)
            else -> throw IllegalArgumentException("unknown option $flag")
        }

        private fun bad(flag: String, expected: String): Nothing =
            throw IllegalArgumentException("$flag must be $expected")
    }
}
