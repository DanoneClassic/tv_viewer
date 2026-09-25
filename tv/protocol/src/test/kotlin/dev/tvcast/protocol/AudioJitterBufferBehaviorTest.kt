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
}
