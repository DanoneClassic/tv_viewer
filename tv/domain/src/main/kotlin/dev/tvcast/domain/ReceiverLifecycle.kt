package dev.tvcast.domain

/** What the TV app reports to [ReceiverLifecycle]. */
sealed interface LifecycleEvent {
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
}

/** The next [lifecycle] and what gets there. */
data class LifecycleStep(val lifecycle: ReceiverLifecycle, val effects: List<LifecycleEffect> = emptyList())

/**
 * docs/architecture.md "Resilience (T7.3)" (specs/features/session/receiver_lifecycle.feature):
 * the receiver serves only while the app is in the foreground, and publishes its service again
 * when its network changes. A pure value: the app keeps the latest one and runs the effects.
 *
 * Whether a session is streaming does not matter here: stopping hands that to [ReceiverSession]
 * (its `ReceiverStopped`), which says BYE user and undoes whatever the session had started.
 */
data class ReceiverLifecycle(
    val serving: Boolean = false,
    /** The latest network report; null until the first one. */
    val network: Set<String>? = null,
    /**
     * The network the service was last published on while serving; null when that is not known
     * (published before any network report arrived).
     */
    val advertisedOn: Set<String>? = null,
) {
    fun on(event: LifecycleEvent): LifecycleStep = when (event) {
        LifecycleEvent.CameToForeground -> cameToForeground()
        LifecycleEvent.LeftForeground -> leftForeground()
        is LifecycleEvent.NetworkChanged -> networkChanged(event.addresses)
    }

    private fun cameToForeground(): LifecycleStep =
        if (serving) {
            LifecycleStep(this)
        } else {
            LifecycleStep(copy(serving = true, advertisedOn = network), listOf(LifecycleEffect.START_SERVING))
        }

    private fun leftForeground(): LifecycleStep =
        if (serving) LifecycleStep(copy(serving = false), listOf(LifecycleEffect.STOP_SERVING)) else LifecycleStep(this)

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
