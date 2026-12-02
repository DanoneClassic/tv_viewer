package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource

/**
 * The decoder's csd-0/csd-1 come from the SPS and PPS that docs/protocol.md §3.2 puts, in Annex-B
 * form, in front of every keyframe's IDR.
 */
class H264CodecConfigTest {
    private val sps = hex("6742c01fda0140")
    private val pps = hex("68ce3c80")
    private val idr = hex("65888040")
    private val nonIdr = hex("419a0c")

    @Test
    fun `SPS and PPS before the IDR become csd-0 and csd-1, each behind a 4-byte start code`() {
        val config = H264CodecConfig.from(annexB(LONG, sps, pps, idr))

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @Test
    fun `3-byte start codes are read as well`() {
        val config = H264CodecConfig.from(annexB(SHORT, sps, pps, idr))

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @Test
    fun `zero bytes trailing a NAL belong to the next start code, not to the NAL`() {
        val config = H264CodecConfig.from(LONG + sps + byteArrayOf(0, 0) + LONG + pps + byteArrayOf(0) + LONG + idr)

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @Test
    fun `the NAL type is read from the low five bits, whatever nal_ref_idc says`() {
        val lowPrioritySps = hex("2742c01f")
        val lowPriorityPps = hex("28ce3c80")

        val config = H264CodecConfig.from(annexB(LONG, lowPrioritySps, lowPriorityPps, idr))

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + lowPrioritySps, pps = LONG + lowPriorityPps))
    }

    @Test
    fun `the first SPS and the first PPS are used, wherever they are in the access unit`() {
        val otherPps = hex("68ee3c80")

        val config = H264CodecConfig.from(annexB(LONG, idr, pps, sps, otherPps))

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @Test
    fun `an SPS that ends the access unit is read to its last byte`() {
        val config = H264CodecConfig.from(annexB(LONG, pps, sps))

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @ParameterizedTest(name = "{0}")
    @ValueSource(strings = ["no PPS", "no SPS", "P-frame", "empty", "no start code"])
    fun `an access unit without both SPS and PPS has no codec config`(case: String) {
        val accessUnit = when (case) {
            "no PPS" -> annexB(LONG, sps, idr)
            "no SPS" -> annexB(LONG, pps, idr)
            "P-frame" -> annexB(LONG, nonIdr)
            "empty" -> ByteArray(0)
            else -> sps + pps
        }

        assertThat(H264CodecConfig.from(accessUnit)).isNull()
    }

    @Test
    fun `an empty NAL between start codes is skipped`() {
        val config = H264CodecConfig.from(LONG + LONG + sps + LONG + pps)

        assertThat(config).isEqualTo(H264CodecConfig(sps = LONG + sps, pps = LONG + pps))
    }

    @Test
    fun `configs with the same bytes are equal, and differ when a parameter set changes`() {
        val config = H264CodecConfig(LONG + sps, LONG + pps)

        assertThat(config).isEqualTo(H264CodecConfig(LONG + sps, LONG + pps))
        assertThat(config.hashCode()).isEqualTo(H264CodecConfig(LONG + sps, LONG + pps).hashCode())
        assertThat(config).isNotEqualTo(H264CodecConfig(LONG + sps, LONG + hex("68ee3c80")))
        assertThat(config).isNotEqualTo(H264CodecConfig(LONG + hex("6742c028"), LONG + pps))
    }

    private companion object {
        val LONG = byteArrayOf(0, 0, 0, 1)
        val SHORT = byteArrayOf(0, 0, 1)

        fun annexB(startCode: ByteArray, vararg nals: ByteArray): ByteArray =
            nals.fold(ByteArray(0)) { out, nal -> out + startCode + nal }

        fun hex(text: String): ByteArray = text.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    }
}
