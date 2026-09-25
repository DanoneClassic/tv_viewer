package dev.tvcast.transport.support

import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TrustStore
import dev.tvcast.transport.MediaPipeline
import dev.tvcast.transport.MonotonicClock
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicLong

/** Time only moves when the test says so; the server's ticks then see the new `now`. */
class FakeClock(start: Long = 0) : MonotonicClock {
    private val now = AtomicLong(start)

    override fun nowMs(): Long = now.get()

    fun set(ms: Long) = now.set(ms)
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

    @Volatile
    var stops = 0
        private set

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
