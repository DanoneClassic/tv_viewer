package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * Direct behaviour test for the ControlWireDto.kt property values and
 * to/from conversions. Reading a DTO's property from *this* class (a
 * different Kotlin class/module boundary than the DTO's own toMessage()/
 * from() bodies) compiles to a real getter call rather than the same-class
 * GETFIELD the DTOs' own methods use, so this is what actually exercises
 * (and lets PIT mutate-and-catch) each generated getter.
 */
class ControlWireDtoTest {

    @Test
    fun `HelloDto exposes its fields and converts to ControlMessage Hello`() {
        val dto = HelloDto(protocolVersion = 1, deviceId = "mac-1", deviceName = "Danil's Mac", pairingToken = "tok")
        assertThat(dto.protocolVersion).isEqualTo(1)
        assertThat(dto.deviceId).isEqualTo("mac-1")
        assertThat(dto.deviceName).isEqualTo("Danil's Mac")
        assertThat(dto.pairingToken).isEqualTo("tok")

        val message = dto.toMessage()
        assertThat(message).isEqualTo(ControlMessage.Hello(1, "mac-1", "Danil's Mac", "tok"))
        assertThat(HelloDto.from(message).deviceId).isEqualTo("mac-1")
    }

    @Test
    fun `DisplayDto exposes its fields and converts to ControlMessage Display`() {
        val dto = DisplayDto(width = 3840, height = 2160, refreshHz = 60)
        assertThat(dto.width).isEqualTo(3840)
        assertThat(dto.height).isEqualTo(2160)
        assertThat(dto.refreshHz).isEqualTo(60)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.Display(3840, 2160, 60))
        assertThat(DisplayDto.from(dto.toMessage()).height).isEqualTo(2160)
    }

    @Test
    fun `HelloAckDto exposes its fields and converts to ControlMessage HelloAck`() {
        val dto = HelloAckDto(
            protocolVersion = 1,
            deviceId = "tv-1",
            deviceName = "Living Room",
            status = "ok",
            nonce = "nonce123",
            display = DisplayDto(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )
        assertThat(dto.protocolVersion).isEqualTo(1)
        assertThat(dto.deviceId).isEqualTo("tv-1")
        assertThat(dto.deviceName).isEqualTo("Living Room")
        assertThat(dto.status).isEqualTo("ok")
        assertThat(dto.nonce).isEqualTo("nonce123")
        assertThat(dto.videoCodecs).isEqualTo(listOf("h264"))
        assertThat(dto.audioCodecs).isEqualTo(listOf("pcm"))

        val message = dto.toMessage()
        assertThat(message.deviceId).isEqualTo("tv-1")
        assertThat(HelloAckDto.from(message).status).isEqualTo("ok")
    }

    @Test
    fun `PairConfirmDto exposes its field and converts to ControlMessage PairConfirm`() {
        val dto = PairConfirmDto(proof = "cHJvb2Y=")
        assertThat(dto.proof).isEqualTo("cHJvb2Y=")
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.PairConfirm("cHJvb2Y="))
        assertThat(PairConfirmDto.from(dto.toMessage()).proof).isEqualTo("cHJvb2Y=")
    }

    @Test
    fun `PairResultDto exposes both true and false ok values and converts to ControlMessage PairResult`() {
        val success = PairResultDto(ok = true, pairingToken = "tok", attemptsLeft = 3)
        assertThat(success.ok).isTrue()
        assertThat(success.pairingToken).isEqualTo("tok")
        assertThat(success.attemptsLeft).isEqualTo(3)
        assertThat(success.toMessage()).isEqualTo(ControlMessage.PairResult(true, "tok", 3))

        val failure = PairResultDto(ok = false, pairingToken = null, attemptsLeft = 0)
        assertThat(failure.ok).isFalse()
        assertThat(failure.pairingToken).isNull()
        assertThat(failure.attemptsLeft).isEqualTo(0)
        assertThat(PairResultDto.from(failure.toMessage()).ok).isFalse()
    }

    @Test
    fun `VideoConfigDto exposes its fields and converts to ControlMessage VideoConfig`() {
        val dto = VideoConfigDto(codec = "h264", width = 1920, height = 1080, fps = 60, bitrate = 12_000_000)
        assertThat(dto.codec).isEqualTo("h264")
        assertThat(dto.width).isEqualTo(1920)
        assertThat(dto.height).isEqualTo(1080)
        assertThat(dto.fps).isEqualTo(60)
        assertThat(dto.bitrate).isEqualTo(12_000_000)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.VideoConfig("h264", 1920, 1080, 60, 12_000_000))
        assertThat(VideoConfigDto.from(dto.toMessage()).bitrate).isEqualTo(12_000_000)
    }

    @Test
    fun `AudioConfigDto exposes its fields and converts to ControlMessage AudioConfig`() {
        val dto = AudioConfigDto(codec = "pcm", sampleRate = 48_000, channels = 2)
        assertThat(dto.codec).isEqualTo("pcm")
        assertThat(dto.sampleRate).isEqualTo(48_000)
        assertThat(dto.channels).isEqualTo(2)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.AudioConfig("pcm", 48_000, 2))
        assertThat(AudioConfigDto.from(dto.toMessage()).channels).isEqualTo(2)
    }

    @Test
    fun `StreamStartDto exposes video and both a present and an absent audio config`() {
        val withAudio = StreamStartDto(VideoConfigDto("h264", 1280, 720, 30, 4_000_000), AudioConfigDto("pcm", 48_000, 2))
        assertThat(withAudio.video.codec).isEqualTo("h264")
        assertThat(withAudio.audio).isNotNull()
        assertThat(withAudio.audio!!.channels).isEqualTo(2)
        assertThat(withAudio.toMessage().audio).isEqualTo(ControlMessage.AudioConfig("pcm", 48_000, 2))

        val withoutAudio = StreamStartDto(VideoConfigDto("h264", 1280, 720, 30, 4_000_000), audio = null)
        assertThat(withoutAudio.audio).isNull()
        assertThat(withoutAudio.toMessage().audio).isNull()
        assertThat(StreamStartDto.from(withoutAudio.toMessage()).audio).isNull()
    }

    @Test
    fun `StreamStartedDto exposes its field and converts to ControlMessage StreamStarted`() {
        val dto = StreamStartedDto(mediaPort = 47801)
        assertThat(dto.mediaPort).isEqualTo(47801)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.StreamStarted(47801))
        assertThat(StreamStartedDto.from(dto.toMessage()).mediaPort).isEqualTo(47801)
    }

    @Test
    fun `ReceiverReportDto exposes its fields and converts to ControlMessage ReceiverReport`() {
        val dto = ReceiverReportDto(received = 598, lost = 2, lateFrames = 5, jitterMs = 4, decodeMs = 9)
        assertThat(dto.received).isEqualTo(598)
        assertThat(dto.lost).isEqualTo(2)
        assertThat(dto.lateFrames).isEqualTo(5)
        assertThat(dto.jitterMs).isEqualTo(4)
        assertThat(dto.decodeMs).isEqualTo(9)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.ReceiverReport(598, 2, 5, 4, 9))
        assertThat(ReceiverReportDto.from(dto.toMessage()).lateFrames).isEqualTo(5)
    }

    @Test
    fun `StreamReconfigureDto exposes its fields and converts to ControlMessage StreamReconfigure`() {
        val dto = StreamReconfigureDto(codec = "h264", width = 1920, height = 1080, fps = 60, bitrate = 8_000_000)
        assertThat(dto.codec).isEqualTo("h264")
        assertThat(dto.width).isEqualTo(1920)
        assertThat(dto.height).isEqualTo(1080)
        assertThat(dto.fps).isEqualTo(60)
        assertThat(dto.bitrate).isEqualTo(8_000_000)
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.StreamReconfigure("h264", 1920, 1080, 60, 8_000_000))
        assertThat(StreamReconfigureDto.from(dto.toMessage()).bitrate).isEqualTo(8_000_000)
    }

    @Test
    fun `PingDto and PongDto expose their field and convert to ControlMessage Ping and Pong`() {
        val ping = PingDto(t = 123456789L)
        assertThat(ping.t).isEqualTo(123456789L)
        assertThat(ping.toMessage()).isEqualTo(ControlMessage.Ping(123456789L))
        assertThat(PingDto.from(ping.toMessage()).t).isEqualTo(123456789L)

        val pong = PongDto(t = 987654321L)
        assertThat(pong.t).isEqualTo(987654321L)
        assertThat(pong.toMessage()).isEqualTo(ControlMessage.Pong(987654321L))
        assertThat(PongDto.from(pong.toMessage()).t).isEqualTo(987654321L)
    }

    @Test
    fun `ByeDto exposes its field and converts to ControlMessage Bye`() {
        val dto = ByeDto(reason = "user")
        assertThat(dto.reason).isEqualTo("user")
        assertThat(dto.toMessage()).isEqualTo(ControlMessage.Bye("user"))
        assertThat(ByeDto.from(dto.toMessage()).reason).isEqualTo("user")
    }
}
