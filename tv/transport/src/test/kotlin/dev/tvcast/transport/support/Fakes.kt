package dev.tvcast.transport.support

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TrustStore
import dev.tvcast.protocol.VideoMeasurements
import dev.tvcast.protocol.VideoReport
import dev.tvcast.transport.MediaPipeline
import dev.tvcast.transport.MonotonicClock
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicLong

/**
 * Time only moves when the test says so; the server's ticks then see the new `now`.
 *
 * [hold] also lets a test freeze the server's input loop: the loop reads the clock once per
 * event, so the next read blocks (with [holding] true) until [release].
 */
class FakeClock(start: Long = 0) : MonotonicClock {
    private val now = AtomicLong(start)

    @Volatile
    private var gate: CountDownLatch? = null

    @Volatile
    var holding = false
        private set

    override fun nowMs(): Long {
        gate?.let {
            holding = true
            it.await()
        }
        return now.get()
    }

    fun set(ms: Long) = now.set(ms)

    fun hold() {
        gate = CountDownLatch(1)
    }

    fun release() {
        val latch = gate
        gate = null
        holding = false
        latch?.countDown()
    }
}

class InMemoryTrustStore(vararg paired: Pair<String, String>, private val failOnPut: Boolean = false) : TrustStore {
    private val tokens = ConcurrentHashMap(paired.toMap())

    override fun get(senderId: String): String? = tokens[senderId]

    override fun put(senderId: String, token: String) {
        if (failOnPut) throw IllegalStateException("storage full")
        tokens[senderId] = token
    }
}

/** Stands in for the UDP media receiver: it "listens" on [port] and records what it was asked to do. */
class RecordingMediaPipeline(
    private val port: Int = 50_000,
    private val failOnStart: Boolean = false,
    private val failOnStop: Boolean = false,
) : MediaPipeline {
    val started = CopyOnWriteArrayList<StreamConfig>()

    /** What the next [takeReport] returns; null means there is nothing to report. */
    @Volatile
    var report: VideoReport? = null

    @Volatile
    var stops = 0
        private set

    /** What the next [takeMeasurements] returns; null means nothing was measured. */
    @Volatile
    var measurements: VideoMeasurements? = null

    override fun takeReport(): VideoReport? = report

    override fun takeMeasurements(): VideoMeasurements? = measurements

    override fun start(config: StreamConfig): Int {
        if (failOnStart) throw IllegalStateException("no decoder")
        started += config
        return port
    }

    override fun stop() {
        if (failOnStop) throw IllegalStateException("decoder stuck")
        stops++
    }
}

/** Remembers every line the server logged, in order. */
class RecordingSessionLog : dev.tvcast.domain.SessionLog {
    private val recorded = CopyOnWriteArrayList<String>()

    val lines: List<String> get() = recorded

    /** Lines written with [debug] / [warn], in order; they are in [lines] too. */
    val debugLines: List<String> get() = debugged
    val warnLines: List<String> get() = warned
    private val debugged = CopyOnWriteArrayList<String>()
    private val warned = CopyOnWriteArrayList<String>()

    override fun record(line: String) {
        recorded += line
    }

    override fun debug(line: String) {
        debugged += line
        record(line)
    }

    override fun warn(line: String) {
        warned += line
        record(line)
    }
}
