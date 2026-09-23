package dev.tvcast.domain.steps

import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloStatus
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Companion.nameOf
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * Step definitions for specs/features/session/receiver_session.feature.
 *
 * Each state named in the feature is reached through real protocol events
 * (connect → HELLO → …), never by constructing internal state, and every
 * assertion looks only at the resulting state and the effects the receiver
 * asks its adapters to perform (what the sender and the viewer would observe).
 */
class ReceiverSessionSteps {

    private val tv = SessionHarness()

    // ---- Given ----

    @Given("the receiver session is in state {word}")
    fun inState(state: String) {
        tv.toState(state)
    }

    @Given("the receiver session is in state showingPin with attemptsLeft {int}")
    fun showingPinWithAttempts(attemptsLeft: Int) {
        tv.toShowingPin()
        assertThat((tv.state as SessionState.ShowingPin).attemptsLeft).isEqualTo(attemptsLeft)
    }

    @Given("the receiver session is in state {word} with sender A already connected")
    fun inStateWithSenderA(state: String) {
        tv.toState(state)
    }

    @Given("the receiver session is in state streaming with the last received frame at time {long} ms")
    fun streamingSince(lastFrameAt: Long) {
        tv.toStreaming(at = lastFrameAt)
    }

    @Given("the receiver session is in state handshaking since time {long} ms")
    fun handshakingSince(since: Long) {
        tv.toHandshaking(at = since)
    }

    // ---- When ----

    @When("^(.+) occurs$")
    fun eventOccurs(event: String) {
        val action = events[event] ?: error("no step mapping for event '$event'")
        action(tv)
    }

    @When("an incorrect PAIR_CONFIRM proof is submitted {int} times in a row")
    fun wrongProofs(times: Int) {
        repeat(times) { tv.confirmWrongPin() }
    }

    @When("a client B connects and sends HELLO")
    fun secondClient() {
        tv.on(SessionEvent.SecondClientConnected)
    }

    @When("the current time reaches {long} ms with no frame received")
    fun timeReachesWithoutFrame(now: Long) {
        tv.tick(now)
    }

    @When("the current time reaches {long} ms with no HELLO received")
    fun timeReachesWithoutHello(now: Long) {
        tv.tick(now)
    }

    // ---- Then ----

    @Then("the session moves to state {word}")
    fun movesTo(state: String) {
        assertThat(nameOf(tv.state)).isEqualTo(state)
    }

    @Then("the session state is {word}")
    fun stateIs(state: String) {
        assertThat(nameOf(tv.state)).isEqualTo(state)
    }

    @Then("the session state is still {word}")
    fun stateIsStill(state: String) {
        assertThat(nameOf(tv.state)).isEqualTo(state)
    }

    @Then("attemptsLeft is {int}")
    fun attemptsLeftIs(attemptsLeft: Int) {
        val result = tv.effects.filterIsInstance<Effect.SendPairResult>().single()
        assertThat(result.attemptsLeft).isEqualTo(attemptsLeft)
    }

    @Then("^the effect is (.+)$")
    fun effectIs(effect: String) {
        val check = effects[effect] ?: error("no step mapping for effect '$effect'")
        check(tv)
    }

    @Then("client B receives BYE with reason busy")
    fun clientBGetsBusy() {
        assertThat(tv.effects).containsExactly(Effect.RejectSecondClient)
    }

    private companion object {
        val events: Map<String, (SessionHarness) -> Unit> = mapOf(
            "a client connects" to { it.connect() },
            "HELLO with a known pairingToken is received" to { it.helloKnown() },
            "HELLO with an unknown or missing pairingToken is received" to { it.helloUnknown() },
            "PAIR_CONFIRM with a correct proof is received" to { it.confirmCorrectPin() },
            "STREAM_START is received" to { it.startStream() },
            "BYE with reason user is received" to { it.bye(ByeReason.USER) },
        )

        val effects: Map<String, (SessionHarness) -> Unit> = mapOf(
            "waiting for HELLO" to { tv ->
                // Nothing is sent yet: the receiver only arms the 5 s handshake deadline.
                assertThat(tv.effects).isEmpty()
            },
            "HELLO_ACK status ok is sent" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK))
            },
            "STREAM_STARTED is sent" to { tv ->
                // The media adapter opens the UDP port and answers STREAM_STARTED{mediaPort}.
                assertThat(tv.effects).containsExactly(Effect.StartMedia(SessionHarness.CONFIG))
            },
            "a 4-digit PIN is shown on screen" to { tv ->
                val shown = tv.effects.filterIsInstance<Effect.ShowPin>().single()
                assertThat(shown.pin).matches("[0-9]{4}")
                val ack = tv.effects.filterIsInstance<Effect.SendHelloAck>().single()
                assertThat(ack.status).isEqualTo(HelloStatus.PAIRING_REQUIRED)
                assertThat(ack.nonce).isNotNull
            },
            "PAIR_RESULT ok true is sent, pairingToken issued" to { tv ->
                val result = tv.effects.filterIsInstance<Effect.SendPairResult>().single()
                assertThat(result.ok).isTrue()
                assertThat(result.pairingToken).isNotBlank()
                assertThat(tv.effects).contains(
                    Effect.StoreTrust(SessionHarness.NEW_SENDER, result.pairingToken!!),
                    Effect.HidePin,
                )
            },
            "PAIR_RESULT ok false is sent" to { tv ->
                val result = tv.effects.filterIsInstance<Effect.SendPairResult>().single()
                assertThat(result.ok).isFalse()
                assertThat(result.pairingToken).isNull()
            },
            "BYE with reason pairing_failed is sent" to { tv ->
                assertThat(tv.effects).contains(Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection)
            },
        )
    }
}
