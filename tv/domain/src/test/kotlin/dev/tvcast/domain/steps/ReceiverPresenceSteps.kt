package dev.tvcast.domain.steps

import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloIntent
import dev.tvcast.domain.HelloStatus
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Adapter
import dev.tvcast.domain.support.SessionHarness.Companion.nameOf
import io.cucumber.java.ParameterType
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * Step definitions for specs/features/session/receiver_presence.feature (ADR-007). Whether the app
 * is shown is reported to the session as the app would report it; every check looks only at what
 * the sender and the person at the TV would observe: the session's state and the effects it asks for.
 */
class ReceiverPresenceSteps {

    private val tv = SessionHarness()

    /** Who connected last: "paired" or "unpaired". */
    private var sender = PAIRED

    @Given("the TV app is {presence}")
    fun appIs(shown: Boolean) {
        if (!shown) tv.hide()
    }

    @Given("the TV app is shown with a session in state {word}")
    fun shownWithSession(state: String) {
        tv.toState(state)
    }

    @Given("the TV may not start its app from the background")
    fun foregroundRefused() {
        tv.failing = setOf(Adapter.FOREGROUND)
    }

    @Given("a {senderKind} sender connects to the TV")
    fun senderConnects(kind: String) {
        sender = kind
        tv.connect()
    }

    @Given("a {senderKind} sender said HELLO with intent user at time {long} ms")
    fun saidHello(kind: String, at: Long) {
        sender = kind
        tv.connect(at)
        says(HelloIntent.USER, at)
    }

    @When("it says HELLO with intent {intent}")
    fun saysHello(intent: HelloIntent?) {
        if (intent == null) {
            // An older sender sends no intent; the session's event then carries its default.
            if (sender == PAIRED) tv.helloKnown() else tv.helloUnknown()
        } else {
            says(intent, tv.now)
        }
    }

    @When("the app is shown at time {long} ms")
    fun appShownAt(at: Long) {
        tv.show(at)
    }

    @When("the app is hidden")
    fun appHidden() {
        tv.hide()
    }

    @When("the time reaches {long} ms and the app is still not shown")
    fun timeReaches(at: Long) {
        tv.tick(at)
    }

    @When("that sender disconnects")
    fun thatSenderDisconnects() {
        tv.on(SessionEvent.Disconnected)
    }

    @When("STREAM_START arrives before the HELLO_ACK")
    fun streamStartEarly() {
        tv.startStream()
    }

    @Then("the receiver {outcome}")
    fun receiver(outcome: String) {
        val check = outcomes[outcome] ?: error("no step mapping for outcome '$outcome'")
        check(tv)
    }

    @Then("the TV is idle")
    fun tvIsIdle() {
        assertThat(nameOf(tv.state)).isEqualTo("advertising")
    }

    @Then("no media is started")
    fun noMediaStarted() {
        assertThat(tv.mediaRunningWith).isNull()
        assertThat(tv.effects).noneMatch { it is Effect.StartMedia }
    }

    @ParameterType("shown|not shown")
    fun presence(text: String): Boolean = text == "shown"

    @ParameterType("paired|unpaired")
    fun senderKind(text: String): String = text

    @ParameterType("user|reconnect|missing")
    fun intent(text: String): HelloIntent? = when (text) {
        "user" -> HelloIntent.USER
        "reconnect" -> HelloIntent.RECONNECT
        else -> null
    }

    @ParameterType(
        "answers HELLO_ACK ok|shows a PIN|brings the app to the foreground and waits|says BYE user and hangs up" +
            "|keeps waiting|does nothing|tries to bring the app forward, says BYE user and hangs up" +
            "|says BYE user, hides the PIN and hangs up|says BYE user, stops the media and hangs up",
    )
    fun outcome(text: String): String = text

    private fun says(intent: HelloIntent, at: Long) {
        if (sender == PAIRED) {
            tv.helloWithIntent(SessionHarness.KNOWN_SENDER, SessionHarness.KNOWN_TOKEN, intent, at)
        } else {
            tv.helloWithIntent(SessionHarness.NEW_SENDER, null, intent, at)
        }
    }

    private companion object {
        const val PAIRED = "paired"

        val BYE_USER = listOf(Effect.SendBye(ByeReason.USER), Effect.CloseConnection)

        /** A goodbye the person at the TV chose (or that only says "not now") shows no error. */
        fun saidByeUser(tv: SessionHarness, before: List<Effect>) {
            assertThat(nameOf(tv.state)).isEqualTo("advertising")
            assertThat(tv.effects).containsExactlyElementsOf(before + BYE_USER)
            assertThat(tv.notice).isNull()
        }

        val outcomes: Map<String, (SessionHarness) -> Unit> = mapOf(
            "answers HELLO_ACK ok" to { tv ->
                assertThat(nameOf(tv.state)).isEqualTo("connected")
                assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK, SessionHarness.IDENTITY))
            },
            "shows a PIN" to { tv ->
                assertThat(nameOf(tv.state)).isEqualTo("showingPin")
                assertThat(tv.pinOnScreen).matches("[0-9]{4}")
                assertThat(tv.effects.filterIsInstance<Effect.SendHelloAck>().single().status)
                    .isEqualTo(HelloStatus.PAIRING_REQUIRED)
            },
            "brings the app to the foreground and waits" to { tv ->
                assertThat(nameOf(tv.state)).isEqualTo("awaitingForeground")
                assertThat(tv.effects).containsExactly(Effect.BringToForeground)
            },
            "keeps waiting" to { tv ->
                assertThat(nameOf(tv.state)).isEqualTo("awaitingForeground")
                assertThat(tv.effects).isEmpty()
            },
            "does nothing" to { tv ->
                assertThat(tv.effects).isEmpty()
                assertThat(tv.notice).isNull()
            },
            "says BYE user and hangs up" to { tv -> saidByeUser(tv, emptyList()) },
            "tries to bring the app forward, says BYE user and hangs up" to { tv ->
                saidByeUser(tv, listOf(Effect.BringToForeground))
            },
            "says BYE user, hides the PIN and hangs up" to { tv ->
                saidByeUser(tv, listOf(Effect.HidePin))
                assertThat(tv.pinOnScreen).isNull()
            },
            "says BYE user, stops the media and hangs up" to { tv ->
                saidByeUser(tv, listOf(Effect.StopMedia))
                assertThat(tv.mediaRunningWith).isNull()
            },
        )
    }
}
