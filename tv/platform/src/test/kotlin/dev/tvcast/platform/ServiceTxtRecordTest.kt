package dev.tvcast.platform

import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.ReceiverIdentity
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class ServiceTxtRecordTest {
    private val identity = ReceiverIdentity(
        protocolVersion = 1,
        deviceId = "8c7e0000-0000-4000-8000-000000000001",
        deviceName = "Living Room TV",
        display = DisplayMode(3840, 2160, 60),
        videoCodecs = listOf("h264", "hevc"),
        audioCodecs = listOf("pcm"),
    )

    @Test
    fun `record carries exactly the keys the sender parses`() {
        val txt = ServiceTxtRecord.of(identity, model = "Sony BRAVIA")

        assertThat(txt).isEqualTo(
            mapOf(
                "v" to "1",
                "id" to "8c7e0000-0000-4000-8000-000000000001",
                "nm" to "Living Room TV",
                "md" to "Sony BRAVIA",
                "res" to "3840x2160",
                "vc" to "h264,hevc",
                "ac" to "pcm",
            ),
        )
    }

    @Test
    fun `model is omitted when unknown`() {
        assertThat(ServiceTxtRecord.of(identity, model = null)).doesNotContainKey("md")
        assertThat(ServiceTxtRecord.of(identity, model = "")).doesNotContainKey("md")
    }

    @Test
    fun `device id is advertised in lowercase`() {
        val txt = ServiceTxtRecord.of(identity.copy(deviceId = "ABCDEF00-1"), model = null)

        assertThat(txt["id"]).isEqualTo("abcdef00-1")
    }
}
