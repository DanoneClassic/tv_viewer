package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatIllegalArgumentException
import org.junit.jupiter.api.Test

/**
 * Behaviour beyond the Cucumber feature: the pure invariant that
 * [AudioJitterBuffer] never accepts a non-positive packet duration, since
 * depth math (`queue.size * packetDurationMs`) would otherwise be nonsense.
 */
class AudioJitterBufferBehaviorTest {

    @Test
    fun rejectsANonPositivePacketDuration() {
        assertThatIllegalArgumentException()
            .isThrownBy { AudioJitterBuffer<Unit>(packetDurationMs = 0) }
    }

    @Test
    fun startsWithZeroDepthAndNotPlaying() {
        val buffer = AudioJitterBuffer<Unit>(packetDurationMs = 5)

        assertThat(buffer.depthMs).isZero()
        assertThat(buffer.isPlaying).isFalse()
    }

    @Test
    fun pullReturnsTheOldestQueuedPacketRatherThanAlwaysSilence() {
        val buffer = AudioJitterBuffer<String>(packetDurationMs = 5)
        // Playback only starts at the 40 ms target (docs/protocol.md §4.6), so fill to it first.
        listOf("first", "second", "3", "4", "5", "6", "7", "8").forEach(buffer::push)

        assertThat(buffer.pull()).isEqualTo("first")
    }

    @Test
    fun pullingOneOfSeveralPacketsDoesNotStopPlaybackWhileMoreRemain() {
        val buffer = AudioJitterBuffer<Unit>(packetDurationMs = 5)
        repeat(9) { buffer.push(Unit) } // 45 ms: past the 40 ms start threshold
        check(buffer.isPlaying)

        buffer.pull()

        assertThat(buffer.isPlaying).isTrue()
    }
}
