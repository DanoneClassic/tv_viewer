package dev.tvcast.transport

import dev.tvcast.domain.LifecycleEvent
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.util.concurrent.Executor

/** docs/architecture.md "Resilience (T7.3)": the app's lifecycle reports, turned into serving calls. */
class ReceiverLifecycleDriverTest {

    private val receiver = RecordingReceiver()
    private val queued = QueuedExecutor()
    private val driver = ReceiverLifecycleDriver(receiver, queued)

    @Test
    fun `coming to the foreground starts serving and leaving it stops serving`() {
        driver.report(LifecycleEvent.CameToForeground)
        driver.report(LifecycleEvent.LeftForeground)
        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "stop")
    }

    @Test
    fun `a new network while serving advertises the service again`() {
        driver.report(LifecycleEvent.NetworkChanged(setOf("192.168.1.20")))
        driver.report(LifecycleEvent.CameToForeground)
        driver.report(LifecycleEvent.NetworkChanged(setOf("10.0.0.5")))
        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "readvertise")
    }

    /** Called on the main thread (onStart/onStop) and the network callback's thread: the slow work runs elsewhere. */
    @Test
    fun `reporting returns at once and the work runs on the driver's executor`() {
        driver.report(LifecycleEvent.CameToForeground)

        assertThat(receiver.calls).isEmpty()
        queued.runAll()
        assertThat(receiver.calls).containsExactly("start")
    }

    @Test
    fun `a call that fails does not keep the next reports from being served`() {
        receiver.failNextStart = true
        driver.report(LifecycleEvent.CameToForeground)
        driver.report(LifecycleEvent.LeftForeground)
        driver.report(LifecycleEvent.CameToForeground)

        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "stop", "start")
    }

    private class RecordingReceiver : ServingControl {
        val calls = mutableListOf<String>()
        var failNextStart = false

        override fun startServing() {
            calls += "start"
            if (failNextStart) {
                failNextStart = false
                throw java.net.BindException("port in use")
            }
        }

        override fun stopServing() {
            calls += "stop"
        }

        override fun readvertise() {
            calls += "readvertise"
        }
    }

    /** Runs nothing until the test says so, like a busy background thread. */
    private class QueuedExecutor : Executor {
        private val tasks = ArrayDeque<Runnable>()

        override fun execute(command: Runnable) {
            tasks += command
        }

        fun runAll() {
            while (tasks.isNotEmpty()) tasks.removeFirst().run()
        }
    }
}
