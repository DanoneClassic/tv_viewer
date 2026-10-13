package dev.tvcast.protocol.steps.audiopath

import dev.tvcast.protocol.AudioReceivePath
import dev.tvcast.protocol.MediaPacket
import dev.tvcast.protocol.MediaPacketHeader
import dev.tvcast.protocol.Stream
import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import io.cucumber.java.en.When
import org.assertj.core.api.Assertions.assertThat

/**
 * Drives [AudioReceivePath] for audio_receive_path.feature. Packet "A" carries PCM bytes of 1,
 * "B" of 2, "C" of 3, so every chunk the player takes can be named: all zero is "silence".
 */
class AudioReceivePathSteps {
    private lateinit var path: AudioReceivePath
    private var sequence = 0
    private var chunk = ByteArray(0)

    @Given("an audio receive path")
    fun anAudioReceivePath() {
        path = AudioReceivePath()
    }

    /** Playback starting with the first 5 ms packet lets each row see exactly what was queued. */
    @Given("an audio receive path that starts playback at once")
    fun anAudioReceivePathThatStartsPlaybackAtOnce() {
        path = AudioReceivePath(startDepthMs = AudioReceivePath.PACKET_DURATION_MS)
    }

    @When("^a datagram arrives that is (.+)$")
    fun aDatagramArrivesThatIs(datagram: String) {
        path.onDatagram(datagramFor(datagram.trim()))
    }

    @Given("audio packet {word} with timestamp {long} has arrived")
    @When("audio packet {word} with timestamp {long} arrives")
    fun audioPacketArrives(name: String, timestamp: Long) {
        path.onDatagram(audio(timestamp = timestamp, pcm = ByteArray(PCM_BYTES) { MARKERS.getValue(name) }))
    }

    @When("the player takes the next chunk")
    fun thePlayerTakesTheNextChunk() {
        chunk = path.nextChunk()
    }

    @Then("the buffered audio depth is {int} ms")
    fun theBufferedAudioDepthIs(depthMs: Int) {
        assertThat(path.depthMs).isEqualTo(depthMs)
    }

    @Then("^the player plays (.+)$")
    fun thePlayerPlays(played: String) {
        val names = mutableListOf<String>()
        while (path.depthMs > 0) names += nameOf(path.nextChunk())
        assertThat(names).containsExactlyElementsOf(expand(played))
    }

    @Then("it gets {int} bytes of silence")
    fun itGetsBytesOfSilence(bytes: Int) {
        assertThat(chunk).hasSize(bytes).containsOnly(0)
    }

    private fun datagramFor(description: String): ByteArray = when (description) {
        "an audio packet with 960 bytes of PCM" -> audio(pcm = ByteArray(960))
        "an audio packet with 956 bytes of PCM" -> audio(pcm = ByteArray(956))
        "an audio packet with 964 bytes of PCM" -> audio(pcm = ByteArray(964))
        "a video packet with 960 bytes of payload" -> packet(Stream.VIDEO, pcm = ByteArray(960))
        "an audio packet that is fragment 1 of 2" -> packet(Stream.AUDIO, pcm = ByteArray(960), count = 2)
        "15 bytes long" -> ByteArray(15)
        else -> error("unknown datagram: $description")
    }

    private fun audio(timestamp: Long = 0, pcm: ByteArray) = packet(Stream.AUDIO, timestamp, pcm)

    private fun packet(stream: Stream, timestamp: Long = 0, pcm: ByteArray, count: Int = 1): ByteArray {
        val header = MediaPacketHeader(stream, false, false, sequence++, sequence.toLong(), timestamp, 0, count)
        return MediaPacket(header, pcm).encode()
    }

    private fun nameOf(chunk: ByteArray): String {
        assertThat(chunk).hasSize(PCM_BYTES)
        return MARKERS.entries.firstOrNull { (_, marker) -> chunk.all { it == marker } }?.key ?: "unknown"
    }

    /** "A, 8 × silence, B" → [A, silence × 8, B]. */
    private fun expand(played: String): List<String> = played.split(",").map(String::trim).flatMap { item ->
        val repeated = Regex("""(\d+) × (\w+)""").matchEntire(item)
        if (repeated == null) listOf(item) else List(repeated.groupValues[1].toInt()) { repeated.groupValues[2] }
    }

    private companion object {
        const val PCM_BYTES = 960
        val MARKERS = mapOf("silence" to 0.toByte(), "A" to 1.toByte(), "B" to 2.toByte(), "C" to 3.toByte())
    }
}
