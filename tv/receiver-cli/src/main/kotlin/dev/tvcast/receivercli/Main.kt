package dev.tvcast.receivercli

import java.util.concurrent.CountDownLatch
import kotlin.system.exitProcess

/**
 * A headless fake TV used for Mac interop tests (`make interop`): prints `READY port=N`, serves
 * until SIGTERM/SIGINT (the shutdown hook releases the main thread so the TV is closed in order).
 */
fun greeting(): String = "tvcast receiver-cli"

fun main(args: Array<String>) {
    val stop = CountDownLatch(1)
    Runtime.getRuntime().addShutdownHook(Thread { stop.countDown() })
    exitProcess(CliRunner(System.out, System.err).run(args.toList()) { stop.await() })
}
