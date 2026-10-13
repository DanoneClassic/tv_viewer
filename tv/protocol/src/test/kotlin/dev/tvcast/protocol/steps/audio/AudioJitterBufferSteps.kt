package dev.tvcast.protocol.steps.audio

import dev.tvcast.protocol.AudioJitterBuffer
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * Step definitions for specs/features/receiver/audio_jitter_buffer.feature
 * (docs/protocol.md §4 rule 6). Own package so its glue cannot clash with
 * other Cucumber suites landing in :protocol at the same time (T1.5).
 *
 * The feature talks about "buffered depth" in milliseconds, not about
 * individual packets. Packets here are fixed-size opaque markers of
 * [PACKET_DURATION_MS] each (docs/protocol.md §3.3: 5 ms of PCM per audio
 * packet), so "depth reaches N ms" is driven by pushing/pulling N / 5
 * packets — the same shape production callers will use.
 */
class AudioJitterBufferSteps {

    private lateinit var buffer: AudioJitterBuffer<Unit>
    private var requestedDepthMs: Int = 0
    private var pulled: Unit? = null

    @Given("an audio jitter buffer with target depth 40 ms")
    fun anAudioJitterBufferWithTargetDepth40Ms() {
        buffer = AudioJitterBuffer(packetDurationMs = PACKET_DURATION_MS)
    }

    @Given("an audio jitter buffer that is playing")
    fun anAudioJitterBufferThatIsPlaying() {
        buffer = AudioJitterBuffer(packetDurationMs = PACKET_DURATION_MS)
        pushUntilDepthReaches(AudioJitterBuffer.TARGET_DEPTH_MS)
        assertThat(buffer.isPlaying).isTrue()
    }

    @Given("the buffer has underrun to 0 ms depth")
    fun theBufferHasUnderrunTo0MsDepth() {
        while (buffer.depthMs > 0) {
            buffer.pull()
        }
        buffer.pull() // one more pull on the empty queue triggers the underrun
        assertThat(buffer.isPlaying).isFalse()
    }

    @When("buffered depth reaches {int} ms")
    fun bufferedDepthReaches(depthMs: Int) {
        requestedDepthMs = depthMs
        pushUntilDepthReaches(depthMs)
    }

    @When("the player pulls the next packet")
    fun thePlayerPullsTheNextPacket() {
        pulled = buffer.pull()
    }

    @Then("^the player gets (silence|a packet)$")
    fun thePlayerGets(result: String) {
        assertThat(pulled != null).isEqualTo(result == "a packet")
    }

    @Then("^playback is (.+)$")
    fun playbackIs(state: String) {
        assertThat(buffer.isPlaying).isEqualTo(state.trim() == "started")
    }

    @Then("^catch-up is triggered: (.+)$")
    fun catchUpIsTriggered(triggered: String) {
        val expected = triggered.trim() == "yes"
        // No catch-up happened iff the buffer still holds exactly what was
        // pushed; catch-up dropped packets iff the resulting depth is lower
        // than what was requested.
        assertThat(buffer.depthMs < requestedDepthMs).isEqualTo(expected)
    }

    @Then("the resulting depth is {int} ms")
    fun theResultingDepthIs(depthMs: Int) {
        assertThat(buffer.depthMs).isEqualTo(depthMs)
    }

    @Then("^audio output is (.+)$")
    fun audioOutputIs(output: String) {
        assertThat(buffer.isPlaying).isEqualTo(output.trim() == "resumed")
    }

    // A while-loop on depthMs would spin forever once depthMs exceeds the
    // catch-up threshold: every push that crosses it is immediately pulled
    // back down to the target, so the loop condition never settles. Instead
    // push exactly the packet count that takes depth from where it is now to
    // the requested depth, one push at a time, so catch-up (if any) is free
    // to act on the way there without the loop trying to out-race it.
    private fun pushUntilDepthReaches(depthMs: Int) {
        val packetsToPush = (depthMs - buffer.depthMs) / PACKET_DURATION_MS
        repeat(packetsToPush) {
            buffer.push(Unit)
        }
    }

    private companion object {
        const val PACKET_DURATION_MS = 5
    }
}
