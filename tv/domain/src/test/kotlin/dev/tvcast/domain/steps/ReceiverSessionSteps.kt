package dev.tvcast.domain.steps

import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.HelloStatus
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Client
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

    @When("a client {word} connects")
    fun anotherClientConnects(name: String) {
        tv.knock(name)
    }

    @Given("a client {word} connects at time {long} ms")
    fun anotherClientConnectsAt(name: String, at: Long) {
        tv.knock(name, at)
    }

    @When("sender A says BYE at time {long} ms")
    fun senderASaysByeAt(at: Long) {
        tv.bye(ByeReason.USER, at)
    }

    @When("sender A's connection drops at time {long} ms")
    fun senderAConnectionDropsAt(at: Long) {
        tv.on(SessionEvent.Disconnected, at)
    }

    @When("the receiver stops")
    fun receiverStops() {
        tv.stop()
    }

    @When("the sender disconnects")
    fun senderDisconnects() {
        tv.on(SessionEvent.Disconnected)
    }

    @When("STREAM_STOP is received")
    fun streamStopReceived() {
        tv.on(SessionEvent.StreamStopReceived)
    }

    @When("PING with t {long} is received")
    fun pingReceived(t: Long) {
        tv.on(SessionEvent.PingReceived(t))
    }

    @When("an unknown message type is received at time {long} ms")
    fun unknownMessageAt(at: Long) {
        tv.on(SessionEvent.UnknownMessageReceived, at = at)
    }

    @When("STREAM_RECONFIGURE with new video settings is received")
    fun streamReconfigureReceived() {
        tv.on(SessionEvent.StreamReconfigureReceived(SessionHarness.RECONFIGURED_VIDEO))
    }

    @When("PING with t {long} is received at time {long} ms")
    fun pingReceivedAtTime(t: Long, at: Long) {
        tv.on(SessionEvent.PingReceived(t), at = at)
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

    @Then("client {word} receives BYE with reason busy")
    fun clientGetsBusy(name: String) {
        assertThat(tv.clients[name]).isEqualTo(Client.BUSY)
    }

    @Then("client {word} is still waiting")
    fun clientIsWaiting(name: String) {
        assertThat(tv.clients[name]).isEqualTo(Client.WAITING)
    }

    @Then("client {word} is let in")
    fun clientIsLetIn(name: String) {
        assertThat(tv.clients[name]).isEqualTo(Client.LET_IN)
        assertThat(tv.effects).doesNotContain(Effect.RejectParkedClient, Effect.RejectSecondClient)
    }

    @Then("client {word} is hung up on without a reply")
    fun clientIsHungUpOn(name: String) {
        assertThat(tv.clients[name]).isEqualTo(Client.HUNG_UP)
    }

    @Then("the session still serves sender A")
    fun sessionStillServesSenderA() {
        assertThat((tv.state as SessionState.Connected).senderId).isEqualTo(SessionHarness.KNOWN_SENDER)
    }

    @Then("a PING is sent")
    fun aPingSent() {
        assertThat(tv.keepaliveSent).anyMatch { it.startsWith("PING ") }
    }

    @Then("no PING is sent")
    fun noPingSent() {
        assertThat(tv.keepaliveSent).noneMatch { it.startsWith("PING ") }
    }

    @Then("PONG with t {long} is sent")
    fun pongWithTSent(t: Long) {
        assertThat(tv.keepaliveSent).contains("PONG $t")
    }

    @Then("the PIN is hidden")
    fun pinIsHidden() {
        assertThat(tv.pinOnScreen).isNull()
    }

    @Then("no effect is produced")
    fun noEffectProduced() {
        assertThat(tv.effects).isEmpty()
    }

    @Then("the streamed video settings are updated")
    fun streamedVideoUpdated() {
        val streaming = tv.state as SessionState.Streaming
        assertThat(streaming.config.video).isEqualTo(SessionHarness.RECONFIGURED_VIDEO)
    }

    @Then("the streamed audio settings are unchanged")
    fun streamedAudioUnchanged() {
        val streaming = tv.state as SessionState.Streaming
        assertThat(streaming.config.audio).isEqualTo(SessionHarness.CONFIG.audio)
    }

    private companion object {
        val events: Map<String, (SessionHarness) -> Unit> = mapOf(
            "a client connects" to { it.connect() },
            "HELLO with a known pairingToken is received" to { it.helloKnown() },
            "HELLO with an unknown or missing pairingToken is received" to { it.helloUnknown() },
            "HELLO with a mismatched protocol version is received" to { it.hello(SessionHarness.KNOWN_SENDER, SessionHarness.KNOWN_TOKEN, version = 2) },
            "PAIR_CONFIRM with a correct proof is received" to { it.confirmCorrectPin() },
            "STREAM_START is received" to { it.startStream() },
            "STREAM_STOP is received" to { it.on(SessionEvent.StreamStopReceived) },
            "BYE with reason user is received" to { it.bye(ByeReason.USER) },
            "the sender disconnects" to { it.on(SessionEvent.Disconnected) },
            "a malformed frame is received" to { it.on(SessionEvent.ProtocolErrorReceived) },
            "an unknown message type is received" to { it.on(SessionEvent.UnknownMessageReceived) },
        )

        val effects: Map<String, (SessionHarness) -> Unit> = mapOf(
            "waiting for HELLO" to { tv ->
                // Nothing is sent yet: the receiver only arms the 5 s handshake deadline.
                assertThat(tv.effects).isEmpty()
            },
            "HELLO_ACK status ok is sent" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK, SessionHarness.IDENTITY))
            },
            "STREAM_STARTED is sent" to { tv ->
                // The media adapter opens the UDP port; its port is then announced in STREAM_STARTED.
                assertThat(tv.effects).containsExactly(
                    Effect.StartMedia(SessionHarness.CONFIG),
                    Effect.SendStreamStarted(SessionHarness.MEDIA_PORT),
                )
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
            "HELLO_ACK version_mismatch and BYE are sent" to { tv ->
                assertThat(tv.effects).contains(
                    Effect.SendHelloAck(HelloStatus.VERSION_MISMATCH, SessionHarness.IDENTITY),
                    Effect.SendBye(ByeReason.VERSION_MISMATCH),
                    Effect.CloseConnection,
                )
            },
            "media is stopped" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.StopMedia)
            },
            "BYE with reason timeout is sent" to { tv ->
                assertThat(tv.effects).contains(
                    Effect.SendBye(ByeReason.TIMEOUT),
                    Effect.CloseConnection,
                )
            },
            "BYE with reason protocol_error is sent" to { tv ->
                assertThat(tv.effects).contains(
                    Effect.SendBye(ByeReason.PROTOCOL_ERROR),
                    Effect.CloseConnection,
                )
            },
            "BYE with reason protocol_error is sent, PIN is hidden" to { tv ->
                assertThat(tv.effects).contains(
                    Effect.SendBye(ByeReason.PROTOCOL_ERROR),
                    Effect.CloseConnection,
                    Effect.HidePin,
                )
            },
            "BYE with reason protocol_error is sent, media stopped" to { tv ->
                assertThat(tv.effects).contains(
                    Effect.SendBye(ByeReason.PROTOCOL_ERROR),
                    Effect.CloseConnection,
                    Effect.StopMedia,
                )
            },
        )
    }
}
