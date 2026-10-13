package dev.tvcast.transport

import dev.tvcast.domain.AudioConfig
import dev.tvcast.transport.support.FakePcmOutput
import dev.tvcast.transport.support.NumberedSource
import dev.tvcast.transport.support.eventually
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger

/**
 * The playback thread (docs/architecture.md, "Threads"): one dedicated thread per stream takes
 * 5 ms chunks from the source and writes them to the output, whose blocking write paces it.
 */
class AudioPlaybackTest {
    private val audio = AudioConfig("pcm", 48_000, 2)
    private val outputs = CopyOnWriteArrayList<FakePcmOutput>()
    private val opened = CopyOnWriteArrayList<AudioConfig>()
    private val playbackThreadSetups = CopyOnWriteArrayList<String>()
    private var nextOutput: () -> FakePcmOutput = { FakePcmOutput() }
    private val playback = AudioPlayback(
        open = { config -> opened += config; nextOutput().also { outputs += it } },
        onPlaybackThread = { playbackThreadSetups += Thread.currentThread().name },
    )

    @AfterEach
    fun tearDown() = playback.stop()

    @Test
    fun `start opens an output for the stream's audio and plays the source's chunks in order`() {
        playback.start(audio, NumberedSource())
        val output = outputs.single()

        output.makeRoom(3)

        eventually { output.written.size == 3 }
        assertThat(opened).containsExactly(audio)
        assertThat(output.written.map { it.first().toInt() }).containsExactly(1, 2, 3)
        assertThat(output.written).allSatisfy { assertThat(it).hasSize(960) }
    }

    @Test
    fun `the chunks are written on the dedicated playback thread, which is set up first`() {
        playback.start(audio, NumberedSource())
        val output = outputs.single()

        output.makeRoom(1)

        eventually { output.written.isNotEmpty() }
        assertThat(playbackThreadSetups).containsExactly(PLAYBACK_THREAD)
        assertThat(output.writerThreads).isNotEmpty().containsOnly(PLAYBACK_THREAD)
    }

    @Test
    fun `stop unblocks the waiting write, ends the thread and only then releases the output`() {
        playback.start(audio, NumberedSource())
        val output = outputs.single()
        eventually { output.writing }

        playback.stop()

        assertThat(output.stops).isEqualTo(1)
        assertThat(output.releases).isEqualTo(1)
        assertThat(output.releasedWhileWriting).isFalse()
        assertThat(output.writing).isFalse()
    }

    @Test
    fun `nothing is written once stop has returned`() {
        playback.start(audio, NumberedSource())
        val output = outputs.single()
        playback.stop()

        output.makeRoom(10)

        assertThat(output.written).isEmpty()
        assertThat(output.writerThreads).hasSizeLessThanOrEqualTo(1)
    }

    @Test
    fun `stop before any start, and a second stop, do nothing`() {
        playback.stop()
        playback.start(audio, NumberedSource())
        playback.stop()
        playback.stop()

        assertThat(outputs.single().releases).isEqualTo(1)
        assertThat(outputs.single().stops).isEqualTo(1)
    }

    @Test
    fun `a new start stops and releases the previous output before opening the next`() {
        playback.start(audio, NumberedSource())
        val first = outputs.single()
        nextOutput = {
            assertThat(first.releases).describedAs("previous output released before the next opens").isEqualTo(1)
            FakePcmOutput()
        }

        playback.start(audio, NumberedSource())

        assertThat(outputs).hasSize(2)
        val second = outputs[1]
        second.makeRoom(1)
        eventually { second.written.isNotEmpty() }
        assertThat(first.written).isEmpty()
    }

    @Test
    fun `a write that fails ends playback quietly and stop still releases the output`() {
        nextOutput = { FakePcmOutput(failingWrite = 0) }
        playback.start(audio, NumberedSource())
        val output = outputs.single()
        eventually { output.writerThreads.isNotEmpty() }

        playback.stop()

        assertThat(output.releases).isEqualTo(1)
        assertThat(output.writerThreads).hasSize(1)
    }

    @Test
    fun `a dead output's throwing write ends playback, so no more chunks are taken, and stop still releases it`() {
        nextOutput = { FakePcmOutput(failingWrite = 0) }
        val taken = AtomicInteger()
        val source = PcmSource { taken.incrementAndGet(); ByteArray(960) }
        playback.start(audio, source)
        val output = outputs.single()
        eventually { output.writerThreads.isNotEmpty() }

        // A loop that survived the failure would keep writing and come back for more.
        output.makeRoom(10)
        playback.stop()

        assertThat(taken.get()).isEqualTo(1)
        assertThat(output.writerThreads).hasSize(1)
        assertThat(output.releases).isEqualTo(1)
    }

    @Test
    fun `a playback thread setup that fails keeps playing at normal priority and stop still releases the output`() {
        val failingSetup = AudioPlayback(
            open = { FakePcmOutput().also { outputs += it } },
            onPlaybackThread = { throw SecurityException("no audio priority") },
        )
        try {
            failingSetup.start(audio, NumberedSource())
            val output = outputs.single()

            output.makeRoom(2)

            eventually { output.written.size == 2 }
        } finally {
            failingSetup.stop()
        }
        assertThat(outputs.single().releases).isEqualTo(1)
    }

    @Test
    fun `an output that cannot be opened fails start and leaves nothing playing`() {
        nextOutput = { throw IllegalStateException("no audio device") }

        assertThatThrownBy { playback.start(audio, NumberedSource()) }.isInstanceOf(IllegalStateException::class.java)
        playback.stop()

        assertThat(outputs).isEmpty()
    }

    private companion object {
        const val PLAYBACK_THREAD = "tvcast-audio-playback"
    }
}
