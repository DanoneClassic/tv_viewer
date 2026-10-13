package dev.tvcast.transport

import dev.tvcast.domain.LifecycleEffect
import dev.tvcast.domain.LifecycleEvent
import dev.tvcast.domain.ReceiverPresence
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.util.concurrent.Executor

/** docs/architecture.md "Resilience (T7.3)" and ADR-007: the service's and the app's lifecycle reports, turned into serving calls. */
class ReceiverLifecycleDriverTest {

    private val receiver = RecordingReceiver()
    private val queued = QueuedExecutor()
    private val driver = ReceiverLifecycleDriver(receiver, queued)

    @Test
    fun `the service starting starts serving and its end stops serving`() {
        driver.report(LifecycleEvent.ServiceStarted)
        driver.report(LifecycleEvent.ServiceStopped)
        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "stop")
    }

    /** ADR-007: leaving the app no longer stops serving; the receiver is only told. */
    @Test
    fun `the app coming to and leaving the foreground tells the receiver it is shown and hidden`() {
        driver.report(LifecycleEvent.ServiceStarted)
        driver.report(LifecycleEvent.CameToForeground)
        driver.report(LifecycleEvent.LeftForeground)
        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "SHOWN", "NOT_SHOWN")
    }

    @Test
    fun `a new network while serving advertises the service again`() {
        driver.report(LifecycleEvent.NetworkChanged(setOf("192.168.1.20")))
        driver.report(LifecycleEvent.ServiceStarted)
        driver.report(LifecycleEvent.NetworkChanged(setOf("10.0.0.5")))
        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "readvertise")
    }

    /** Called on the main thread (onStart/onStop) and the network callback's thread: the slow work runs elsewhere. */
    @Test
    fun `reporting returns at once and the work runs on the driver's executor`() {
        driver.report(LifecycleEvent.ServiceStarted)

        assertThat(receiver.calls).isEmpty()
        queued.runAll()
        assertThat(receiver.calls).containsExactly("start")
    }

    @Test
    fun `a call that fails does not keep the next reports from being served`() {
        receiver.failNextStart = true
        driver.report(LifecycleEvent.ServiceStarted)
        driver.report(LifecycleEvent.ServiceStopped)
        driver.report(LifecycleEvent.ServiceStarted)

        queued.runAll()

        assertThat(receiver.calls).containsExactly("start", "stop", "start")
    }

    /** A swallowed failure (say, the control port still taken) must still be diagnosable. */
    @Test
    fun `a call that fails is reported with the effect it was running`() {
        val failures = mutableListOf<Pair<LifecycleEffect, Exception>>()
        val reporting = ReceiverLifecycleDriver(receiver, queued) { effect, error -> failures += effect to error }
        receiver.failNextStart = true

        reporting.report(LifecycleEvent.ServiceStarted)
        queued.runAll()

        assertThat(failures).hasSize(1)
        assertThat(failures.single().first).isEqualTo(LifecycleEffect.START_SERVING)
        assertThat(failures.single().second).isInstanceOf(java.net.BindException::class.java)
    }

    @Test
    fun `calls that succeed report no failure`() {
        val failures = mutableListOf<LifecycleEffect>()
        val reporting = ReceiverLifecycleDriver(receiver, queued) { effect, _ -> failures += effect }

        reporting.report(LifecycleEvent.ServiceStarted)
        reporting.report(LifecycleEvent.CameToForeground)
        reporting.report(LifecycleEvent.LeftForeground)
        reporting.report(LifecycleEvent.ServiceStopped)
        queued.runAll()

        assertThat(failures).isEmpty()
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

        override fun presenceChanged(presence: ReceiverPresence) {
            calls += presence.name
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
