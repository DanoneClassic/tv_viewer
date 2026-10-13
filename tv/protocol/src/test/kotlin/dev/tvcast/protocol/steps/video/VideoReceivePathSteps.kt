package dev.tvcast.protocol.steps.video

import dev.tvcast.protocol.MediaPacket
import dev.tvcast.protocol.MediaPacketHeader
import dev.tvcast.protocol.ReassembledFrame
import dev.tvcast.protocol.Stream
import dev.tvcast.protocol.VideoFrameSink
import dev.tvcast.protocol.VideoReceivePath
import dev.tvcast.protocol.VideoReport
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/** Drives [VideoReceivePath] with the datagram notation described in video_receive_path.feature. */
class VideoReceivePathSteps {
    private val declined = mutableSetOf<Long>()
    private val offered = mutableListOf<Long>()
    private val taken = mutableListOf<Long>()
    private var surface = true
    private val decoder = object : VideoFrameSink {
        override val canRender: Boolean get() = surface

        override fun offer(frame: ReassembledFrame): Boolean {
            offered += frame.frameId
            return (surface && frame.frameId !in declined).also { if (it) taken += frame.frameId }
        }
    }
    private val path = VideoReceivePath(decoder)

    private var nowMs = 0L
    private var videoSequence = 0
    private var audioSequence = 0
    private var previous: ByteArray? = null
    private var requests = 0

    @Given("a video receive path")
    fun aVideoReceivePath() = Unit

    @Given("the decoder declines frame {long}")
    fun theDecoderDeclines(frameId: Long) {
        declined += frameId
    }

    @When("datagrams {} arrive")
    fun datagramsArrive(tokens: String) {
        tokens.split(',').map(String::trim).filter(String::isNotEmpty).forEach(::arrive)
    }

    @Given("datagrams {} have arrived")
    fun datagramsHaveArrived(tokens: String) = datagramsArrive(tokens)

    @Given("a receiver report has been taken")
    fun aReportHasBeenTaken() {
        path.takeReport()
        path.takeMeasurements()
    }

    @Then("the frames handed to the decoder are {}")
    fun theFramesHandedToTheDecoderAre(frameIds: String) {
        assertThat(offered).isEqualTo(parseLongList(frameIds))
    }

    @Then("the decoder has taken {}")
    fun theDecoderHasTaken(frameIds: String) {
        assertThat(taken).isEqualTo(parseLongList(frameIds))
    }

    @Then("{int} KEYFRAME_REQUEST is sent")
    fun keyframeRequestsSent(expected: Int) {
        assertThat(requests).isEqualTo(expected)
    }

    @Then("the receiver report has received {long}, lost {long} and lateFrames {long}")
    fun theReportHas(received: Long, lost: Long, lateFrames: Long) {
        assertThat(path.takeReport()).isEqualTo(VideoReport(received, lost, lateFrames))
    }

    @Then("the receiver report has jitterMs {long}")
    fun theReportHasJitter(jitterMs: Long) {
        assertThat(path.takeMeasurements().jitterMs).isEqualTo(jitterMs)
    }

    private fun arrive(token: String) {
        when {
            token == "~" -> videoSequence++
            token == "dup" -> deliver(checkNotNull(previous) { "dup needs a datagram before it" })
            token == "audio" -> deliver(audioDatagram())
            token == "junk" -> deliver(ByteArray(JUNK_SIZE))
            token == "nosurface" -> surface = false
            token == "surface" -> surfaceAppears()
            token.startsWith("+") -> nowMs += token.removePrefix("+").removeSuffix("ms").toLong()
            else -> deliver(videoDatagram(token))
        }
    }

    private fun surfaceAppears() {
        surface = true
        if (path.onSurfaceAvailable(nowMs)) requests++
    }

    private fun deliver(datagram: ByteArray) {
        previous = datagram
        if (path.onDatagram(datagram, nowMs)) requests++
    }

    /** `10K`, `11` or `12.0/2`. */
    private fun videoDatagram(token: String): ByteArray {
        val keyframe = token.endsWith("K")
        val frame = token.removeSuffix("K")
        val frameId = frame.substringBefore('.').toLong()
        val fragment = frame.substringAfter('.', missingDelimiterValue = "0/1")
        val header = MediaPacketHeader(
            stream = Stream.VIDEO,
            keyframe = keyframe,
            codecConfig = keyframe,
            sequence = videoSequence++,
            frameId = frameId,
            timestamp = frameId * TICKS_PER_FRAME,
            fragmentIndex = fragment.substringBefore('/').toInt(),
            fragmentCount = fragment.substringAfter('/').toInt(),
        )
        return MediaPacket(header, byteArrayOf(frameId.toByte())).encode()
    }

    private fun audioDatagram(): ByteArray {
        val header = MediaPacketHeader(Stream.AUDIO, false, false, audioSequence++, 0, 0, 0, 1)
        return MediaPacket(header, ByteArray(AUDIO_PAYLOAD)).encode()
    }

    private companion object {
        const val JUNK_SIZE = 5
        const val AUDIO_PAYLOAD = 960
        const val TICKS_PER_FRAME = 900L
    }
}
