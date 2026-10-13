package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/** Beyond video_receive_path.feature: the timestamp ring and the meter's own bookkeeping. */
class JitterMeterTest {
    private val meter = JitterMeter()

    @Test
    fun `an interval across the u32 timestamp wrap is measured like any other`() {
        meter.onFrame(timestamp = 0xFFFF_FFFFL - 899, arrivedAtMs = 0)
        meter.onFrame(timestamp = 0, arrivedAtMs = 25)

        assertThat(meter.take()).isEqualTo(15)
    }

    @Test
    fun `taking the jitter starts the next period from zero but keeps the last frame`() {
        meter.onFrame(timestamp = 0, arrivedAtMs = 0)
        meter.onFrame(timestamp = 900, arrivedAtMs = 30)
        assertThat(meter.take()).isEqualTo(20)

        assertThat(meter.take()).isZero()
        meter.onFrame(timestamp = 1800, arrivedAtMs = 40)
        assertThat(meter.take()).isZero()
    }
}
