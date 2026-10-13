package dev.tvcast.protocol.steps.video

import dev.tvcast.protocol.LossReport
import dev.tvcast.protocol.LossTracker
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

class LossTrackingSteps {
    private val tracker = LossTracker()
    private var firstReport: LossReport? = null

    @Given("a loss tracker for the video stream")
    fun aLossTracker() = Unit

    @When("packets with sequence {} arrive in order")
    fun packetsArriveInOrder(sequences: String) {
        parseIntList(sequences).forEach(tracker::onPacket)
    }

    @Given("packets with sequence {} have arrived in that order")
    fun packetsHaveArrived(sequences: String) {
        packetsArriveInOrder(sequences)
    }

    @When("a packet with sequence {int} arrives")
    fun aPacketArrives(sequence: Int) {
        tracker.onPacket(sequence)
    }

    @Given("a packet with sequence {int} has arrived")
    fun aPacketHasArrived(sequence: Int) {
        aPacketArrives(sequence)
    }

    @Then("lost count is {long}")
    fun lostCountIs(expected: Long) {
        assertThat(tracker.lost).isEqualTo(expected)
    }

    @Then("received count is {long}")
    fun receivedCountIs(expected: Long) {
        assertThat(tracker.received).isEqualTo(expected)
    }

    @Then("the highest sequence seen is {int}")
    fun highestSequenceIs(expected: Int) {
        assertThat(tracker.highestSequence).isEqualTo(expected)
    }

    @When("a receiver report is taken")
    fun aReportIsTaken() {
        firstReport = tracker.takeReport()
    }

    @Then("the report has received {long} and lost {long}")
    fun theReportHas(received: Long, lost: Long) {
        assertThat(firstReport).isEqualTo(LossReport(received = received, lost = lost))
    }

    @Then("the next report has received {long} and lost {long}")
    fun theNextReportHas(received: Long, lost: Long) {
        assertThat(tracker.takeReport()).isEqualTo(LossReport(received = received, lost = lost))
    }
}
