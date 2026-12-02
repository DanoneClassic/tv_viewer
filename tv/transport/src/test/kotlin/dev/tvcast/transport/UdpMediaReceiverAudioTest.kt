package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.VideoConfig
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.support.MediaSender
import dev.tvcast.transport.support.RecordingAudioSink
import dev.tvcast.transport.support.RecordingVideoSink
import dev.tvcast.transport.support.audioDatagram
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import java.net.InetAddress
import java.util.concurrent.atomic.AtomicInteger

/**
 * Audio on the media port (docs/protocol.md §2.2 STREAM_START audio, §3.3, §4.6): strm=1 datagrams
 * go to the speaker's jitter buffer, never to the video path, its keyframe gate or its report.
 */
class UdpMediaReceiverAudioTest {
    private val video = RecordingVideoSink()
    private val keyframeRequests = AtomicInteger()
    private val pcm48kStereo = AudioConfig("pcm", 48_000, 2)
    private val videoConfig = VideoConfig("h264", 1920, 1080, 60, 12_000_000)
    private val opened = mutableListOf<UdpMediaReceiver>()

    @AfterEach
    fun tearDown() = opened.forEach(UdpMediaReceiver::stop)

    private fun receiver(audio: AudioSink, video: VideoSink = this.video) = UdpMediaReceiver(
        video = video,
        audio = audio,
        onKeyframeRequest = { keyframeRequests.incrementAndGet() },
        address = InetAddress.getLoopbackAddress(),
    ).also { opened += it }

    /** 40 ms of audio, packets numbered 1..8 in their PCM bytes: enough to start playback. */
    private fun MediaSender.sendAudio(packets: IntRange = 1..8) = packets.forEach { n ->
        send(audioDatagram(sequence = n, timestamp = n * 240L, pcm = ByteArray(960) { n.toByte() }))
    }

    @Test
    fun `a stream with audio starts the speaker, which plays the audio datagrams`() {
        val speaker = RecordingAudioSink()
        val media = receiver(speaker)

        MediaSender(media.start(StreamConfig(videoConfig, pcm48kStereo))).use { sender ->
            sender.sendAudio()

            assertThat(speaker.started).containsExactly(pcm48kStereo)
            val source = checkNotNull(speaker.source)
            var chunk = ByteArray(0)
            eventually { source.nextChunk().also { chunk = it }.first() != 0.toByte() }
            assertThat(chunk).hasSize(960).containsOnly(1)
        }
    }

    @Test
    fun `a stream without audio leaves the speaker off`() {
        val speaker = RecordingAudioSink()

        MediaSender(receiver(speaker).start(StreamConfig(videoConfig, audio = null))).use { sender ->
            sender.sendAudio()
            sender.frame(1, keyframe = true)

            eventually { video.taken.isNotEmpty() }
            assertThat(speaker.started).isEmpty()
        }
    }

    @ParameterizedTest(name = "{0} {1} Hz {2} ch")
    @CsvSource("opus, 48000, 2", "pcm, 44100, 2", "pcm, 48000, 1")
    fun `audio in a format other than pcm 48 kHz stereo is not played, the video still is`(codec: String, rate: Int, channels: Int) {
        val speaker = RecordingAudioSink()

        receiver(speaker).start(StreamConfig(videoConfig, AudioConfig(codec, rate, channels)))

        assertThat(speaker.started).isEmpty()
        assertThat(video.started).containsExactly(videoConfig)
    }

    @Test
    fun `a speaker that cannot start leaves the stream running with video only`() {
        val media = receiver(RecordingAudioSink(failOnStart = true))

        MediaSender(media.start(StreamConfig(videoConfig, pcm48kStereo))).use { sender ->
            sender.sendAudio()
            sender.frame(1, keyframe = true)

            eventually { video.taken.isNotEmpty() }
        }
    }

    @Test
    fun `stop stops the speaker, and a stream without audio does not`() {
        val speaker = RecordingAudioSink()
        val media = receiver(speaker)

        media.start(StreamConfig(videoConfig, pcm48kStereo))
        media.stop()
        assertThat(speaker.stops).isEqualTo(1)

        media.start(StreamConfig(videoConfig, audio = null))
        media.stop()
        assertThat(speaker.stops).isEqualTo(1)
    }

    @Test
    fun `a decoder that fails to stop does not keep the speaker playing`() {
        val speaker = RecordingAudioSink()
        val media = receiver(speaker, video = RecordingVideoSink(failOnStop = true))
        media.start(StreamConfig(videoConfig, pcm48kStereo))

        assertThatThrownBy { media.stop() }.isInstanceOf(IllegalStateException::class.java)

        assertThat(speaker.stops).isEqualTo(1)
    }

    @Test
    fun `lost audio packets do not count in the video report or ask for a keyframe`() {
        val media = receiver(RecordingAudioSink())

        MediaSender(media.start(StreamConfig(videoConfig, pcm48kStereo))).use { sender ->
            sender.frame(1, keyframe = true)
            sender.sendAudio(1..2)
            sender.sendAudio(7..8) // audio sequence numbers 3..6 lost
            sender.frame(2)

            eventually { 2L in video.offered }
            assertThat(video.offered).containsExactly(1L, 2L)
            assertThat(media.takeReport()).isEqualTo(VideoReport(received = 2, lost = 0, lateFrames = 0))
            assertThat(keyframeRequests.get()).isZero()
        }
    }
}
