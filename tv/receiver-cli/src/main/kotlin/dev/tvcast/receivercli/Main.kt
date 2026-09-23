package dev.tvcast.receivercli

/**
 * A headless fake TV used for Mac interop tests (`make interop`). Real
 * wiring (transport listeners, domain session) lands with the tasks that
 * bring the protocol and transport layers to life.
 */
fun greeting(): String = "tvcast receiver-cli"

fun main() {
    println(greeting())
}
