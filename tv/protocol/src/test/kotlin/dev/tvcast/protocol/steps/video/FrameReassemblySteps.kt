package dev.tvcast.protocol.steps.video

import dev.tvcast.protocol.FrameReassembler
import dev.tvcast.protocol.MediaPacket
import dev.tvcast.protocol.MediaPacketHeader
import dev.tvcast.protocol.Stream
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

class FrameReassemblySteps {
    private val reassembler = FrameReassembler()
    private val completed = mutableListOf<Long>()
    private val fragmentCounts = mutableMapOf<Long, Int>()
    private var nowMs = 0L

    @Given("a reassembler for the video stream")
    fun aReassembler() = Unit

    @When("fragments {} of frame {long} with fragmentCount {int} arrive")
    fun fragmentsArrive(indices: String, frameId: Long, fragmentCount: Int) {
        parseIntList(indices).forEach { arrive(frameId, it, fragmentCount) }
    }

    @Given("fragments {} of frame {long} with fragmentCount {int} have arrived")
    fun fragmentsHaveArrived(indices: String, frameId: Long, fragmentCount: Int) {
        fragmentsArrive(indices, frameId, fragmentCount)
    }

    @Given("fragment {int} of frame {long} with fragmentCount {int} arrives at time {long} ms")
    fun fragmentArrivesAt(index: Int, frameId: Long, fragmentCount: Int, atMs: Long) {
        nowMs = atMs
        arrive(frameId, index, fragmentCount)
    }

    @When("fragment {int} of frame {long} arrives at time {long} ms")
    fun knownFrameFragmentArrivesAt(index: Int, frameId: Long, atMs: Long) {
        fragmentArrivesAt(index, frameId, fragmentCounts.getValue(frameId), atMs)
    }

    @When("fragments of frame {long} with fragmentCount {int} arrive one per millisecond from time {long} ms")
    fun fragmentsArriveOnePerMillisecond(frameId: Long, fragmentCount: Int, startMs: Long) {
        for (index in 0 until fragmentCount) fragmentArrivesAt(index, frameId, fragmentCount, startMs + index)
    }

    @When("time advances to {long} ms with no other fragments arriving")
    fun timeAdvances(toMs: Long) {
        nowMs = toMs
        reassembler.expireStale(nowMs)
    }

    @Then("completed frames are {}")
    fun completedFramesAre(expected: String) {
        assertThat(completed).containsExactlyElementsOf(parseLongList(expected))
    }

    @Then("lateFrames count is {long}")
    fun lateFramesCountIs(expected: Long) {
        assertThat(reassembler.lateFrames).isEqualTo(expected)
    }

    @Then("^frame (\\d+) is (still incomplete and not discarded|discarded as stale)$")
    fun frameStateIs(frameId: Long, state: String) {
        val discarded = state == "discarded as stale"
        assertThat(reassembler.isPending(frameId)).isEqualTo(!discarded)
        assertThat(reassembler.staleFrames).isEqualTo(if (discarded) 1L else 0L)
    }

    private fun arrive(frameId: Long, index: Int, fragmentCount: Int) {
        fragmentCounts[frameId] = fragmentCount
        val header = MediaPacketHeader(
            stream = Stream.VIDEO,
            keyframe = false,
            codecConfig = false,
            sequence = 0,
            frameId = frameId,
            timestamp = 0,
            fragmentIndex = index,
            fragmentCount = fragmentCount,
        )
        reassembler.accept(MediaPacket(header, byteArrayOf(index.toByte())), nowMs).completed
            ?.let { completed += it.frameId }
    }
}
