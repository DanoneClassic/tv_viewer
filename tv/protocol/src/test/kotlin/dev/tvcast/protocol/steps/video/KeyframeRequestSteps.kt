package dev.tvcast.protocol.steps.video

import dev.tvcast.protocol.DecodabilityGate
import dev.tvcast.protocol.FrameDecision
import dev.tvcast.protocol.KeyframeRequestLimiter
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * The gate only sees what the reassembler hands it (completed frames in
 * frameId order, plus loss signals), so frame numbers in these steps name
 * the frames for readability; the gate's decision depends on their order
 * and keyframe flag, not their ids.
 */
class KeyframeRequestSteps {
    private val gate = DecodabilityGate(KeyframeRequestLimiter())
    private var lastDecision: FrameDecision? = null
    private var lastLossRequested: Boolean? = null

    @Given("a decodability gate for the video stream")
    fun aGate() = Unit

    @Given("a decodability gate for the video stream with no prior request")
    fun aGateWithNoPriorRequest() = Unit

    @Given("frame {long} was lost")
    fun frameWasLost(@Suppress("UNUSED_PARAMETER") frameId: Long) {
        gate.onFrameLost(nowMs = 0)
    }

    @Given("frame {long} was lost at time {long} ms, sending a KEYFRAME_REQUEST")
    fun frameWasLostSendingRequest(@Suppress("UNUSED_PARAMETER") frameId: Long, atMs: Long) {
        assertThat(gate.onFrameLost(nowMs = atMs)).isTrue()
    }

    @Given("frame {long} was dropped by the gate")
    fun frameWasDropped(@Suppress("UNUSED_PARAMETER") frameId: Long) {
        assertThat(gate.onFrame(isKeyframe = false, nowMs = 0).decision).isEqualTo(FrameDecision.DROP)
    }

    @Given("keyframe {long} has been decoded")
    fun keyframeHasBeenDecoded(@Suppress("UNUSED_PARAMETER") frameId: Long) {
        assertThat(gate.onFrame(isKeyframe = true, nowMs = 0).decision).isEqualTo(FrameDecision.DECODE)
    }

    @When("frame {long} arrives with keyframe {word}")
    fun frameArrives(@Suppress("UNUSED_PARAMETER") frameId: Long, isKeyframe: String) {
        lastDecision = gate.onFrame(isKeyframe = isKeyframe.toBooleanStrict(), nowMs = 0).decision
    }

    @When("frame {long} is also lost before any keyframe arrives")
    fun frameIsAlsoLost(@Suppress("UNUSED_PARAMETER") frameId: Long) {
        gate.onFrameLost(nowMs = 0)
    }

    @When("frame {long} is lost at time {long} ms")
    @When("frame {long} is also lost at time {long} ms")
    fun frameIsLostAt(@Suppress("UNUSED_PARAMETER") frameId: Long, atMs: Long) {
        lastLossRequested = gate.onFrameLost(nowMs = atMs)
    }

    @Then("the frame is {word}")
    fun theFrameIs(decision: String) {
        assertThat(lastDecision).isEqualTo(decisionNamed(decision))
    }

    @Then("frame {long} with keyframe {word} is {word}")
    fun frameWithKeyframeIs(@Suppress("UNUSED_PARAMETER") frameId: Long, isKeyframe: String, decision: String) {
        val actual = gate.onFrame(isKeyframe = isKeyframe.toBooleanStrict(), nowMs = 0).decision
        assertThat(actual).isEqualTo(decisionNamed(decision))
    }

    @Then("a KEYFRAME_REQUEST is sent")
    fun aRequestIsSent() {
        assertThat(lastLossRequested).isTrue()
    }

    @Then("a KEYFRAME_REQUEST is sent again: {word}")
    fun aRequestIsSentAgain(yesNo: String) {
        assertThat(lastLossRequested).isEqualTo(yesNo == "yes")
    }

    private fun decisionNamed(name: String): FrameDecision = when (name) {
        "decoded" -> FrameDecision.DECODE
        "dropped" -> FrameDecision.DROP
        else -> error("unknown decision '$name'")
    }
}
