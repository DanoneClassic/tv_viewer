package dev.tvcast.domain

/** What the TV app reports to [ReceiverLifecycle]. */
sealed interface LifecycleEvent {
    /** The receiver's foreground service runs (started at boot, after an update, or by the app; ADR-007). */
    data object ServiceStarted : LifecycleEvent

    /** The receiver's service ends (the system or the person stopped it). */
    data object ServiceStopped : LifecycleEvent

    /** The app is visible again (Android `onStart`). */
    data object CameToForeground : LifecycleEvent

    /** The app is no longer visible (Android `onStop`: Home, another app, the TV going to sleep). */
    data object LeftForeground : LifecycleEvent

    /** The TV's usable network is now the one with these [addresses]; empty when it has none. */
    data class NetworkChanged(val addresses: Set<String>) : LifecycleEvent
}

/** What the app is asked to do. */
enum class LifecycleEffect {
    /** Listen for senders and advertise the service. */
    START_SERVING,

    /** End the session (BYE user, media released), stop listening and stop advertising. */
    STOP_SERVING,

    /** Publish the service again, so it is announced on the current network. */
    READVERTISE,

    /** Tell the receiver its app is shown ([ReceiverPresence.SHOWN]): a waiting sender is answered. */
    REPORT_SHOWN,

    /** Tell the receiver its app is hidden ([ReceiverPresence.NOT_SHOWN]): an active session ends with BYE user. */
    REPORT_HIDDEN,
}

/** The next [lifecycle] and what gets there. */
data class LifecycleStep(val lifecycle: ReceiverLifecycle, val effects: List<LifecycleEffect> = emptyList())

/**
 * docs/architecture.md "Resilience (T7.3)" as changed by ADR-007
 * (specs/features/session/receiver_lifecycle.feature): the receiver serves while its service runs,
 * is told when the app is shown or hidden, and publishes its service again when its network
 * changes. A pure value: the app keeps the latest one and runs the effects.
 *
 * Whether a session is streaming does not matter here: hiding and stopping hand that to
 * [ReceiverSession] (`ReceiverHidden`, `ReceiverStopped`), which says BYE user and undoes whatever
 * the session had started.
 */
data class ReceiverLifecycle(
    val serving: Boolean = false,
    /** Whether the app is shown, as last reported. */
    val shown: Boolean = false,
    /** The latest network report; null until the first one. */
    val network: Set<String>? = null,
    /**
     * The network the service was last published on while serving; null when that is not known
     * (published before any network report arrived).
     */
    val advertisedOn: Set<String>? = null,
) {
    fun on(event: LifecycleEvent): LifecycleStep = when (event) {
        LifecycleEvent.ServiceStarted -> started()
        LifecycleEvent.ServiceStopped -> stopped()
        LifecycleEvent.CameToForeground -> cameToForeground()
        LifecycleEvent.LeftForeground -> leftForeground()
        is LifecycleEvent.NetworkChanged -> networkChanged(event.addresses)
    }

    private fun started(): LifecycleStep =
        if (serving) {
            LifecycleStep(this)
        } else {
            LifecycleStep(copy(serving = true, advertisedOn = network), listOf(LifecycleEffect.START_SERVING))
        }

    private fun stopped(): LifecycleStep =
        if (serving) LifecycleStep(copy(serving = false), listOf(LifecycleEffect.STOP_SERVING)) else LifecycleStep(this)

    /** The app may be opened before its service has reported in: it serves then, so the app is never shown idle and deaf. */
    private fun cameToForeground(): LifecycleStep {
        if (shown) return LifecycleStep(this)
        val serve = started()
        return LifecycleStep(serve.lifecycle.copy(shown = true), serve.effects + LifecycleEffect.REPORT_SHOWN)
    }

    private fun leftForeground(): LifecycleStep =
        if (shown) LifecycleStep(copy(shown = false), listOf(LifecycleEffect.REPORT_HIDDEN)) else LifecycleStep(this)

    /**
     * Only a usable network that differs from the one the service was published on is worth a new
     * publication. The first report after a start is the network that start already published on.
     * Losing the network forgets where the service was published, so the same addresses coming
     * back (Wi-Fi off and on) count as new: the old announcement went down with the interface.
     */
    private fun networkChanged(addresses: Set<String>): LifecycleStep {
        val reported = copy(network = addresses)
        return when {
            !serving -> LifecycleStep(reported)
            advertisedOn == null || addresses.isEmpty() -> LifecycleStep(reported.copy(advertisedOn = addresses))
            addresses == advertisedOn -> LifecycleStep(reported)
            else -> LifecycleStep(reported.copy(advertisedOn = addresses), listOf(LifecycleEffect.READVERTISE))
        }
    }
}
