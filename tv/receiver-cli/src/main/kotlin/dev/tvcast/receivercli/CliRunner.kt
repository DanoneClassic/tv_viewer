package dev.tvcast.receivercli

import java.io.PrintStream

/**
 * The CLI's flow without process plumbing: parse, start the fake TV, announce it on stdout in one
 * machine-readable line (`READY port=N`), run [whileRunning] (main blocks there until the process
 * is told to stop), then close the TV so the port is released.
 */
class CliRunner(private val out: PrintStream, private val err: PrintStream) {

    /** @return the process exit code: 0 after a normal run, 2 for bad arguments. */
    fun run(args: List<String>, whileRunning: () -> Unit): Int {
        val options = try {
            CliOptions.parse(args)
        } catch (e: IllegalArgumentException) {
            err.println(e.message)
            return USAGE_ERROR
        }
        FakeTv.start(options).use { tv ->
            out.println("READY port=${tv.port}")
            out.flush()
            whileRunning()
        }
        return 0
    }

    private companion object {
        const val USAGE_ERROR = 2
    }
}
