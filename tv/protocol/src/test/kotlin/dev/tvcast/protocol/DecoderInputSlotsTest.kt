package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

/**
 * Which input buffer a frame goes into. A codec hands its input buffers back asynchronously, and
 * a burst of frames (the configuring one, or a screen change on the Mac) can briefly find none
 * free. Declining such a frame breaks the P-frame chain and forces a keyframe, so frames wait in a
 * short FIFO instead, never blocking the caller; only an overflowing FIFO declines.
 */
class DecoderInputSlotsTest {
    private val slots = DecoderInputSlots()
    private val keyframe = DecoderInput(byteArrayOf(1), 0, isKeyframe = true)
    private val newerKeyframe = DecoderInput(byteArrayOf(2), 16_666, isKeyframe = true)
    private val pFrame = DecoderInput(byteArrayOf(3), 33_333, isKeyframe = false)

    private fun frame(n: Int) = DecoderInput(byteArrayOf(n.toByte()), n * 16_666L, isKeyframe = false)

    @Test
    fun `a frame goes into a buffer the codec has handed back`() {
        assertThat(slots.onInputAvailable(4)).isNull()

        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(4, pFrame))
    }

    @Test
    fun `a queued placement names the buffer and the frame for the adapter`() {
        slots.onInputAvailable(4)

        val placement = slots.offer(pFrame, configuring = false) as InputPlacement.Queue

        assertThat(placement.index).isEqualTo(4)
        assertThat(placement.input).isEqualTo(pFrame)
    }

    @Test
    fun `buffers are used in the order the codec handed them back, each once`() {
        slots.onInputAvailable(4)
        slots.onInputAvailable(1)

        assertThat(slots.offer(keyframe, configuring = false)).isEqualTo(InputPlacement.Queue(4, keyframe))
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(1, pFrame))
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Held)
    }

    @Test
    fun `a frame with no free buffer is held until one comes back`() {
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Held)

        assertThat(slots.onInputAvailable(7)).isEqualTo(InputPlacement.Queue(7, pFrame))
    }

    @Test
    fun `a burst with no buffers is queued in arrival order as buffers come back`() {
        val burst = listOf(frame(1), frame(2), frame(3))

        assertThat(burst.map { slots.offer(it, configuring = false) }).containsOnly(InputPlacement.Held)

        assertThat(listOf(5, 2, 9).map { slots.onInputAvailable(it) }).containsExactly(
            InputPlacement.Queue(5, frame(1)),
            InputPlacement.Queue(2, frame(2)),
            InputPlacement.Queue(9, frame(3)),
        )
        assertThat(slots.onInputAvailable(0)).isNull()
    }

    /** 8 frames ≈ 133 ms at 60 fps: a burst fits, a stuck codec does not hide behind an ever-growing queue. */
    @ParameterizedTest(name = "{0} frames waiting → last one declined: {1}")
    @CsvSource("1, false", "7, false", "8, false", "9, true")
    fun `at most eight frames wait by default`(offered: Int, overflows: Boolean) {
        val placements = (1..offered).map { slots.offer(frame(it), configuring = false) }

        val last: InputPlacement = if (overflows) InputPlacement.Declined else InputPlacement.Held
        assertThat(placements.last()).isEqualTo(last)
        assertThat(placements.dropLast(1)).allSatisfy { assertThat(it).isEqualTo(InputPlacement.Held) }
    }

    @Test
    fun `an overflowing FIFO is emptied, so no frame of the broken chain is queued later`() {
        (1..9).forEach { slots.offer(frame(it), configuring = false) }

        assertThat(slots.onInputAvailable(0)).isNull()
        assertThat(slots.offer(frame(10), configuring = false)).isEqualTo(InputPlacement.Queue(0, frame(10)))
    }

    @Test
    fun `after an overflow later frames wait again`() {
        (1..9).forEach { slots.offer(frame(it), configuring = false) }

        assertThat(slots.offer(frame(10), configuring = false)).isEqualTo(InputPlacement.Held)
        assertThat(slots.onInputAvailable(3)).isEqualTo(InputPlacement.Queue(3, frame(10)))
        assertThat(slots.onInputAvailable(4)).isNull()
    }

    @Test
    fun `the capacity is a constructor parameter`() {
        val small = DecoderInputSlots(capacity = 2)

        assertThat((1..3).map { small.offer(frame(it), configuring = false) })
            .containsExactly(InputPlacement.Held, InputPlacement.Held, InputPlacement.Declined)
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
        assertThat(slots.onInputAvailable(1)).isNull()
    }

    @Test
    fun `a frame after the held configuring frame waits behind it`() {
        slots.offer(keyframe, configuring = true)

        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Held)
        assertThat(slots.onInputAvailable(0)).isEqualTo(InputPlacement.Queue(0, keyframe))
        assertThat(slots.onInputAvailable(1)).isEqualTo(InputPlacement.Queue(1, pFrame))
    }

    @Test
    fun `a configuring frame drops the older frames waiting, then newer ones wait behind it`() {
        slots.offer(frame(1), configuring = false)
        slots.offer(frame(2), configuring = false)

        assertThat(slots.offer(keyframe, configuring = true)).isEqualTo(InputPlacement.Held)
        slots.offer(frame(3), configuring = false)

        assertThat(listOf(0, 1, 2).map { slots.onInputAvailable(it) })
            .containsExactly(InputPlacement.Queue(0, keyframe), InputPlacement.Queue(1, frame(3)), null)
    }

    @Test
    fun `a configuring frame is never declined, even when the FIFO is full`() {
        (1..8).forEach { slots.offer(frame(it), configuring = false) }

        assertThat(slots.offer(keyframe, configuring = true)).isEqualTo(InputPlacement.Held)
        assertThat(slots.onInputAvailable(0)).isEqualTo(InputPlacement.Queue(0, keyframe))
        assertThat(slots.onInputAvailable(1)).isNull()
    }

    @Test
    fun `buffers that come back with nothing waiting are used by later frames in order`() {
        assertThat(listOf(3, 6).map { slots.onInputAvailable(it) }).containsOnlyNulls()

        assertThat(slots.offer(frame(1), configuring = false)).isEqualTo(InputPlacement.Queue(3, frame(1)))
        assertThat(slots.offer(frame(2), configuring = false)).isEqualTo(InputPlacement.Queue(6, frame(2)))
        assertThat(slots.offer(frame(3), configuring = false)).isEqualTo(InputPlacement.Held)
    }

    /** The adapter's way out when a waiting frame never reached the codec: the frames behind it reference it. */
    @Test
    fun `after dropping the waiting frames no older frame is handed to a later buffer`() {
        (1..3).forEach { slots.offer(frame(it), configuring = false) }

        slots.dropWaiting()

        assertThat(slots.onInputAvailable(0)).isNull()
        assertThat(slots.offer(frame(4), configuring = false)).isEqualTo(InputPlacement.Queue(0, frame(4)))
    }

    @Test
    fun `a buffer handed back to the slots is free again`() {
        slots.onInputAvailable(5)
        slots.offer(pFrame, configuring = false)

        assertThat(slots.onInputAvailable(5)).isNull()
        assertThat(slots.offer(pFrame, configuring = false)).isEqualTo(InputPlacement.Queue(5, pFrame))
    }
}
