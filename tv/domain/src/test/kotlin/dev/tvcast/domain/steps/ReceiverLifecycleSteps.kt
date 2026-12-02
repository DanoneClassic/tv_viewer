package dev.tvcast.domain.steps

import dev.tvcast.domain.LifecycleEffect
import dev.tvcast.domain.LifecycleEvent
import dev.tvcast.domain.ReceiverLifecycle
import io.cucumber.java.ParameterType
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * Step definitions for specs/features/session/receiver_lifecycle.feature. Every state is reached
 * through the events the app reports (its service starting and stopping, foreground changes, network reports), and every check looks
 * only at what the app is asked to do.
 */
class ReceiverLifecycleSteps {

    private var lifecycle = ReceiverLifecycle()
    private var effects: List<LifecycleEffect> = emptyList()

    @Given("the receiver app is {lifecycleState}")
    fun appIs(state: String) {
        when (state) {
            "not started" -> Unit
            "serving" -> on(LifecycleEvent.ServiceStarted)
            "shown" -> {
                on(LifecycleEvent.ServiceStarted)
                on(LifecycleEvent.CameToForeground)
            }
            "stopped" -> {
                on(LifecycleEvent.ServiceStarted)
                on(LifecycleEvent.ServiceStopped)
            }
            else -> error("unknown lifecycle state '$state'")
        }
    }

    @Given("the receiver app is serving on network {network}")
    fun servingOn(addresses: Set<String>) {
        on(LifecycleEvent.NetworkChanged(addresses))
        on(LifecycleEvent.ServiceStarted)
        assertThat(effects).containsExactly(LifecycleEffect.START_SERVING)
    }

    @When("the service starts")
    fun serviceStarts() = on(LifecycleEvent.ServiceStarted)

    @When("the service stops")
    fun serviceStops() = on(LifecycleEvent.ServiceStopped)

    @When("the app comes to the foreground")
    fun comesToForeground() = on(LifecycleEvent.CameToForeground)

    @When("the app leaves the foreground")
    fun leavesForeground() = on(LifecycleEvent.LeftForeground)

    @When("the network changes to {network}")
    fun networkChanges(addresses: Set<String>) = on(LifecycleEvent.NetworkChanged(addresses))

    @Then("serving starts")
    fun servingStarts() {
        assertThat(effects).containsExactly(LifecycleEffect.START_SERVING)
    }

    @Then("serving stops")
    fun servingStops() {
        assertThat(effects).containsExactly(LifecycleEffect.STOP_SERVING)
    }

    @Then("the receiver is shown")
    fun receiverShown() {
        assertThat(effects).containsExactly(LifecycleEffect.REPORT_SHOWN)
    }

    @Then("the receiver is hidden")
    fun receiverHidden() {
        assertThat(effects).containsExactly(LifecycleEffect.REPORT_HIDDEN)
    }

    @Then("serving starts and the receiver is shown")
    fun servingStartsShown() {
        assertThat(effects).containsExactly(LifecycleEffect.START_SERVING, LifecycleEffect.REPORT_SHOWN)
    }

    @Then("the service is advertised again")
    fun advertisedAgain() {
        assertThat(effects).containsExactly(LifecycleEffect.READVERTISE)
    }

    @Then("nothing changes")
    fun nothingChanges() {
        assertThat(effects).isEmpty()
    }

    @ParameterType("not started|serving|shown|stopped")
    fun lifecycleState(state: String): String = state

    /** A network named by its addresses, comma separated, or "none". */
    @ParameterType("none|[0-9a-f.:]+(?:, [0-9a-f.:]+)*")
    fun network(addresses: String): Set<String> =
        if (addresses == "none") emptySet() else addresses.split(", ").toSet()

    private fun on(event: LifecycleEvent) {
        val step = lifecycle.on(event)
        lifecycle = step.lifecycle
        effects = step.effects
    }
}
