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

    @When("^client B's first frame is HELLO from (the active sender|another sender) at time (\\d+) ms$")
    fun parkedHello(who: String, at: Long) {
        val senderId = if (who == "the active sender") tv.activeSender() else "mac-device-other"
        tv.parkedHello(senderId, at)
    }

    @When("the receiver stops")
    fun receiverStops() {
        tv.stop()
    }

    @When("the person leaves the TV app")
    fun personLeavesApp() {
        tv.hide()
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

    // ---- Pairing back-off (docs/protocol.md §2.4, ADR-006) ----

    /** When the most recent pairing window ran out of attempts. */
    private var lastFailureAt: Long = 0

    @Given("{int} pairing window(s) has/have failed in a row, {int} minutes apart")
    fun windowsFailed(failures: Int, minutesApart: Int) {
        repeat(failures) { i ->
            val at = i * minutesApart * MINUTE_MS
            tv.connect(at).helloUnknown(at)
            failCurrentWindow()
        }
    }

    @Given("^(an unpaired sender|a paired sender with its valid pairingToken|a paired sender with a wrong pairingToken|a sender speaking another protocol version) says HELLO (\\d+) ms after the last failure$")
    fun saysHelloAfterLastFailure(sender: String, elapsed: Long) {
        helloFrom(sender, lastFailureAt + elapsed)
    }

    @Given("an unpaired sender says HELLO at time {long} ms")
    fun unpairedHelloAt(at: Long) {
        helloFrom(UNPAIRED, at)
    }

    @Given("it enters {int} wrong PIN(s)")
    fun entersWrongPins(wrong: Int) {
        repeat(wrong) { tv.confirmWrongPin() }
    }

    @Then("pairing fails with attemptsLeft 0")
    fun pairingFails() {
        assertThat(nameOf(tv.state)).isEqualTo("advertising")
        assertThat(tv.effects).containsExactly(
            Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = 0),
            Effect.HidePin,
            Effect.SendBye(ByeReason.PAIRING_FAILED),
            Effect.CloseConnection,
        )
        lastFailureAt = tv.now
    }

    @Then("PAIR_RESULT ok false reports attemptsLeft {int}")
    fun wrongPinReports(attemptsLeft: Int) {
        assertThat(nameOf(tv.state)).isEqualTo("showingPin")
        assertThat(tv.effects).containsExactly(
            Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = attemptsLeft),
        )
    }

    @When("an unpaired sender says HELLO right away")
    fun unpairedHelloRightAway() {
        helloFrom(UNPAIRED, tv.now)
    }

    @When("that pairing window fails as well")
    fun thatWindowFails() {
        failCurrentWindow()
    }

    @When("that pairing window ends because {}")
    fun thatWindowEnds(ending: String) {
        val end = windowEndings[ending] ?: error("no step mapping for window ending '$ending'")
        end(tv)
        assertThat(nameOf(tv.state)).isEqualTo("advertising")
    }

    @When("it pairs with the correct PIN after {int} wrong PINs")
    fun pairsAfterWrongPins(wrong: Int) {
        repeat(wrong) { tv.confirmWrongPin() }
        tv.confirmCorrectPin()
        assertThat(nameOf(tv.state)).isEqualTo("connected")
    }

    @Then("pairing is refused")
    fun pairingRefused() {
        assertThat(nameOf(tv.state)).isEqualTo("advertising")
        assertThat(tv.effects).containsExactly(Effect.SendBye(ByeReason.PAIRING_FAILED), Effect.CloseConnection)
        assertThat(tv.pinOnScreen).isNull()
    }

    @Then("pairing is offered")
    fun pairingOffered() {
        assertThat(nameOf(tv.state)).isEqualTo("showingPin")
        val ack = tv.effects.filterIsInstance<Effect.SendHelloAck>().single()
        assertThat(ack.status).isEqualTo(HelloStatus.PAIRING_REQUIRED)
        assertThat(tv.pinOnScreen).matches("[0-9]{4}")
    }

    @Then("the sender is connected without a PIN")
    fun connectedWithoutPin() {
        assertThat(nameOf(tv.state)).isEqualTo("connected")
        assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK, SessionHarness.IDENTITY))
        assertThat(tv.pinOnScreen).isNull()
    }

    /** Probes both sides of the lock's end: refused exactly at [lockMs], offered 1 ms later. */
    @Then("pairing stays locked for {long} ms after the last failure")
    fun pairingLockedFor(lockMs: Long) {
        helloFrom(UNPAIRED, lastFailureAt + lockMs)
        pairingRefused()
        helloFrom(UNPAIRED, lastFailureAt + lockMs + 1)
        pairingOffered()
    }

    /** A fresh connection from [sender] at [at], then its HELLO. */
    private fun helloFrom(sender: String, at: Long) {
        tv.connect(at)
        when (sender) {
            UNPAIRED -> tv.helloUnknown(at)
            "a paired sender with its valid pairingToken" -> tv.helloKnown(at)
            "a paired sender with a wrong pairingToken" -> tv.hello(SessionHarness.KNOWN_SENDER, "not-the-issued-token", at = at)
            "a sender speaking another protocol version" ->
                tv.hello(SessionHarness.KNOWN_SENDER, SessionHarness.KNOWN_TOKEN, version = 2, at = at)
            else -> error("unknown sender '$sender'")
        }
    }

    /** Spends what is left of the window on screen (3 attempts at most) on wrong PINs, until it fails. */
    private fun failCurrentWindow() {
        repeat(3) { if (tv.state is SessionState.ShowingPin) tv.confirmWrongPin() }
        assertThat(tv.effects).contains(Effect.SendBye(ByeReason.PAIRING_FAILED))
        lastFailureAt = tv.now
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

    @Then("the old session ends without a BYE: {}")
    fun oldSessionEnds(undone: String) {
        val teardown = sessionEndings[undone] ?: error("no step mapping for '$undone'")
        assertThat(tv.effects).containsExactlyElementsOf(teardown + Effect.CloseConnection + Effect.AdmitParkedClient)
    }

    @Then("no error is shown")
    fun noErrorShown() {
        assertThat(tv.notice).isNull()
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

    @Then("a RECEIVER_REPORT is sent")
    fun aReportSent() {
        assertThat(tv.effects).contains(Effect.SendReceiverReport)
    }

    @Then("no RECEIVER_REPORT is sent")
    fun noReportSent() {
        assertThat(tv.effects).doesNotContain(Effect.SendReceiverReport)
    }

    @Then("a KEYFRAME_REQUEST is sent")
    fun aKeyframeRequestSent() {
        assertThat(tv.effects).containsExactly(Effect.SendKeyframeRequest)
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
        const val MINUTE_MS = 60_000L
        const val UNPAIRED = "an unpaired sender"

        /** PIN_WAIT_TIMEOUT_MS + 1: the first tick after the 120 s PIN wait. */
        const val PIN_WAIT_EXPIRED_MS = 120_001L

        val sessionEndings: Map<String, List<Effect>> = mapOf(
            "its connection is closed" to emptyList(),
            "its media is stopped and its connection closed" to listOf(Effect.StopMedia),
            "its PIN is hidden and its connection closed" to listOf(Effect.HidePin),
        )

        val windowEndings: Map<String, (SessionHarness) -> Unit> = mapOf(
            "the PIN wait times out" to { it.tick(it.now + PIN_WAIT_EXPIRED_MS) },
            "the sender says BYE" to { it.bye(ByeReason.USER) },
            "the sender disconnects" to { it.on(SessionEvent.Disconnected) },
            "the sender sends a malformed frame" to { it.on(SessionEvent.ProtocolErrorReceived) },
        )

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
            "the video path asks for a keyframe" to { it.on(SessionEvent.KeyframeRequested) },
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
            // The goodbye comes after the teardown and is the last frame before the close.
            "BYE with reason user is sent" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.SendBye(ByeReason.USER), Effect.CloseConnection)
            },
            "BYE with reason user is sent, PIN is hidden" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.HidePin, Effect.SendBye(ByeReason.USER), Effect.CloseConnection)
            },
            "BYE with reason user is sent, media stopped, a waiting sender let in" to { tv ->
                assertThat(tv.effects).containsExactly(
                    Effect.StopMedia,
                    Effect.SendBye(ByeReason.USER),
                    Effect.CloseConnection,
                    Effect.AdmitParkedClient,
                )
            },
            "BYE with reason user is sent, media stopped" to { tv ->
                assertThat(tv.effects).containsExactly(Effect.StopMedia, Effect.SendBye(ByeReason.USER), Effect.CloseConnection)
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
