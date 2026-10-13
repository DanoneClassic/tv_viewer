package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Which input buffer a frame goes into. A codec hands its input buffers back asynchronously, and
 * only some time after it started, so the frame that configured it would otherwise find none free
 * and be lost, leaving the picture black until the next keyframe. That one frame is held instead,
 * never waited for.
 */
class DecoderInputSlotsTest {
    private val slots = DecoderInputSlots()
    private val keyframe = DecoderInput(byteArrayOf(1), 0, isKeyframe = true)
    private val newerKeyframe = DecoderInput(byteArrayOf(2), 16_666, isKeyframe = true)
    private val pFrame = DecoderInput(byteArrayOf(3), 33_333, isKeyframe = false)

    @Test
    fun `a frame goes into a buffer the codec has handed back`() {
        assertThat(slots.onInputAvailable(4)).isNull()

        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(4, pFrame))
    }

    @Test
    fun `buffers are used in the order the codec handed them back, each once`() {
        slots.onInputAvailable(4)
        slots.onInputAvailable(1)

        assertThat(slots.offer(keyframe, configuring = false)).isEqualTo(InputPlacement.Queue(4, keyframe))
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(1, pFrame))
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Declined)
    }

    @Test
    fun `a frame with no free buffer is declined`() {
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Declined)
    }

    @Test
    fun `the configuring frame is held until the first buffer comes back, then goes into it`() {
        assertThat(slots.offer(keyframe, configuring = true)).isEqualTo(InputPlacement.Held)

        assertThat(slots.onInputAvailable(0)).isEqualTo(InputPlacement.Queue(0, keyframe))
        assertThat(slots.onInputAvailable(1)).isNull()
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(1, pFrame))
    }

    @Test
    fun `a configuring frame with a buffer already free goes straight in`() {
        slots.onInputAvailable(2)

        assertThat(slots.offer(keyframe, configuring = true)).isEqualTo(InputPlacement.Queue(2, keyframe))
        assertThat(slots.onInputAvailable(3)).isNull()
    }

    @Test
    fun `a newer configuring frame replaces the held one`() {
        slots.offer(keyframe, configuring = true)

        assertThat(slots.offer(newerKeyframe, configuring = true)).isEqualTo(InputPlacement.Held)
        assertThat(slots.onInputAvailable(0)).isEqualTo(InputPlacement.Queue(0, newerKeyframe))
    }

    @Test
    fun `a frame after the held one, still with no buffer, is declined and the held frame kept`() {
        slots.offer(keyframe, configuring = true)

        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Declined)
        assertThat(slots.onInputAvailable(0)).isEqualTo(InputPlacement.Queue(0, keyframe))
    }

    @Test
    fun `a buffer handed back to the slots is free again`() {
        slots.onInputAvailable(5)
        slots.offer(pFrame, configuring = false)

        assertThat(slots.onInputAvailable(5)).isNull()
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(5, pFrame))
    }
}
