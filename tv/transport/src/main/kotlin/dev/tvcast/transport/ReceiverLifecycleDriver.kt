package dev.tvcast.transport

import dev.tvcast.domain.LifecycleEffect
import dev.tvcast.domain.LifecycleEvent
import dev.tvcast.domain.ReceiverLifecycle
import dev.tvcast.domain.ReceiverPresence
import java.util.concurrent.Executor
import java.util.concurrent.Executors

/** What [ReceiverLifecycleDriver] asks of the receiver; the app's composition root implements it. */
interface ServingControl {
    /** Listen on the control port and advertise. Blocking socket setup. */
    fun startServing()

    /** End the session (BYE user), stop listening and advertising. Blocks until the session has ended. */
    fun stopServing()

    /** Publish the service again on the current network. */
    fun readvertise()

    /** The app is now [presence] (ADR-007): hidden ends an active session with BYE user, shown answers a waiting sender. */
    fun presenceChanged(presence: ReceiverPresence)
}

/**
 * Feeds the service's and the app's lifecycle reports (docs/architecture.md "Resilience (T7.3)", ADR-007) through
 * [ReceiverLifecycle] and runs what it decides on [executor], one report at a time and in the
 * order reported. Reporting never blocks: the reports come from the main thread (the service, onStart, onStop)
 * and the network callback's thread, and serving calls block on sockets.
 *
 * The executor must run tasks one at a time (the default is a single thread); [lifecycle] is only
 * touched there. A serving call that throws is handed to [onFailure] (on that thread), so the app
 * can log it; the default ignores it.
 */
class ReceiverLifecycleDriver(
    private val receiver: ServingControl,
    private val executor: Executor = Executors.newSingleThreadExecutor { Thread(it, "tvcast-lifecycle").apply { isDaemon = true } },
    private val onFailure: (LifecycleEffect, Exception) -> Unit = { _, _ -> },
) {
    private var lifecycle = ReceiverLifecycle()

    fun report(event: LifecycleEvent) = executor.execute { handle(event) }

    private fun handle(event: LifecycleEvent) {
        val step = lifecycle.on(event)
        lifecycle = step.lifecycle
        step.effects.forEach(::run)
    }

    /**
     * A call that throws (say, the control port is still taken) leaves that call undone but must not
     * end the driver: the next foreground change tries again.
     */
    private fun run(effect: LifecycleEffect) {
        try {
            when (effect) {
                LifecycleEffect.START_SERVING -> receiver.startServing()
                LifecycleEffect.STOP_SERVING -> receiver.stopServing()
                LifecycleEffect.READVERTISE -> receiver.readvertise()
                LifecycleEffect.REPORT_SHOWN -> receiver.presenceChanged(ReceiverPresence.SHOWN)
                LifecycleEffect.REPORT_HIDDEN -> receiver.presenceChanged(ReceiverPresence.NOT_SHOWN)
            }
        } catch (e: Exception) {
            // The screen shows the session state, which is still idle; the log says why.
            onFailure(effect, e)
        }
    }
}
