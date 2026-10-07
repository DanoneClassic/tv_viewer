package dev.tvcast.receivercli

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.io.ByteArrayOutputStream
import java.io.PrintStream
import java.net.InetAddress
import java.net.Socket

class CliRunnerTest {

    private val out = ByteArrayOutputStream()
    private val err = ByteArrayOutputStream()

    private fun run(args: List<String>, whileRunning: () -> Unit = {}): Int =
        CliRunner(PrintStream(out), PrintStream(err)).run(args, whileRunning)

    @Test
    fun `it prints one machine readable READY line with the bound port and listens until told to stop`() {
        var reachable = false
        val code = run(listOf("--pin", "1234")) {
            val port = Regex("READY port=([0-9]+)").find(out.toString())!!.groupValues[1].toInt()
            Socket(InetAddress.getLoopbackAddress(), port).use { reachable = it.isConnected }
        }

        assertThat(code).isEqualTo(0)
        assertThat(reachable).isTrue()
        assertThat(out.toString().lines().filter { it.isNotEmpty() }).hasSize(1)
    }

    @Test
    fun `bad arguments print the reason on stderr and exit with 2 without starting`() {
        val code = run(listOf("--pin", "12"))

        assertThat(code).isEqualTo(2)
        assertThat(err.toString()).contains("--pin")
        assertThat(out.toString()).isEmpty()
    }

    @Test
    fun `the port is released once the cli has stopped`() {
        var port = 0
        run(emptyList()) { port = Regex("port=([0-9]+)").find(out.toString())!!.groupValues[1].toInt() }

        java.net.ServerSocket(port, 1, InetAddress.getLoopbackAddress()).close()
    }
}
