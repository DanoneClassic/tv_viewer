package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlFrameDecoder
import dev.tvcast.protocol.ControlMessage
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.channels.trySendBlocking
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import java.io.IOException
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * One control-channel TCP connection (docs/protocol.md §2.1). It frames outgoing messages,
 * turns the incoming byte stream into decoded frames, and knows nothing about the session.
 *
 * Nothing here blocks its caller on the peer: frames are queued for a writer thread of their
 * own, at most [outboundCapacity] of them. A peer that stops reading fills that queue and is then
 * hung up on, instead of stalling whoever sends to it.
 */
class ControlConnection(
    private val socket: Socket,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val readBufferSize: Int = DEFAULT_READ_BUFFER,
    outboundCapacity: Int = DEFAULT_OUTBOUND_CAPACITY,
    private val closeTimeout: Duration = DEFAULT_CLOSE_TIMEOUT,
) : ControlChannel {
    /** One extra slot so the end-of-stream marker always fits behind a full queue. */
    private val outbound = ArrayBlockingQueue<ByteArray>(outboundCapacity + 1)

    @Volatile
    private var closing = false

    /** Completed by [close]: ends [incoming] at once, while the socket is still being read. */
    private val stopDelivering = CompletableDeferred<Unit>()

    /** Only one read of the socket ever runs: [incoming]'s, or the discarding one [close] starts. */
    private val readerStarted = AtomicBoolean(false)

    /** Counted down once the peer's stream has ended (or the socket was closed under the read). */
    private val inputEnded = CountDownLatch(1)

    /** Counted down once the writer has finished and closed the socket. */
    private val writerDone = CountDownLatch(1)

    init {
        // §2: control frames are tiny and latency-sensitive; Nagle would hold them back.
        socket.tcpNoDelay = true
        thread(name = "tvcast-control-writer", isDaemon = true) { writeQueued() }
    }

    /**
     * Every frame the peer sends, decoded, including decode errors. Completes when the peer
     * closes, the connection breaks, or [close] is called. Single use: collect it once.
     *
     * The socket is read with plain blocking reads on [io]. A slow collector blocks the reader
     * once the flow's small buffer is full, so the socket is no longer read and TCP flow control
     * holds the peer back. Blocking reads ignore coroutine cancellation, so a collector that stops
     * early closes the connection.
     *
     * [close] ends the flow at once, but the read goes on, discarding, until the socket closes. It
     * is not shut down for input: on BSD and macOS bytes the peer sends after that are answered
     * with a reset, which would cut off the frames still being flushed. That is also why the read
     * is not a child of the flow, which would otherwise wait for it.
     */
    override fun incoming(): Flow<ControlDecodeResult> = channelFlow {
        startReading(deliver = { trySendBlocking(it).isSuccess }, onEnd = { channel.close() })
        stopDelivering.invokeOnCompletion { channel.close() }
        awaitClose { this@ControlConnection.close() }
    }

    /**
     * Queues one encoded frame without waiting. Returns false if the connection is closing or
     * the peer has fallen [outboundCapacity] frames behind; in that case it is hung up on.
     */
    override fun send(message: ControlMessage): Boolean {
        if (closing) return false
        // The last slot is kept free for the end-of-queue marker.
        if (outbound.remainingCapacity() > 1 && outbound.offer(ControlFrameCodec.encode(message))) return true
        abort()
        return false
    }

    /**
     * Stops delivering, writes the frames already queued (e.g. a final BYE), then closes once the
     * peer has closed its side. A peer that does not finish within [closeTimeout] is cut off anyway.
     */
    override fun close() {
        closing = true
        outbound.offer(END_OF_QUEUE)
        stopDelivering.complete(Unit)
        // A refused sender is never collected, yet its HELLO must still be read and discarded.
        startReading(deliver = { false }, onEnd = {})
        // A short-lived watchdog: the writer may be stuck in a blocking write that only closing
        // the socket can end. (Plain threads and latches: this runs on Android 9, minSdk 28.)
        thread(name = "tvcast-control-close", isDaemon = true) { cutOffIfStuck() }
    }

    /**
     * Closes at once, dropping anything still queued; the marker releases a waiting writer. The
     * socket is closed first so that writer finds nothing left to linger on.
     */
    override fun abort() {
        closing = true
        socket.close()
        outbound.offer(END_OF_QUEUE)
    }

    /**
     * Starts the one and only read of the socket, unless one is already running (then [onEnd]
     * runs at once). The read is not tied to any collector: it lasts until the socket ends.
     */
    private fun startReading(deliver: (ControlDecodeResult) -> Boolean, onEnd: () -> Unit) {
        if (!readerStarted.compareAndSet(false, true)) return onEnd()
        CoroutineScope(io + readFailureIgnored).launch {
            try {
                readFrames(deliver)
            } finally {
                inputEnded.countDown()
                onEnd()
            }
        }
    }

    /**
     * Hands each decoded frame to [deliver] until [deliver] refuses one, then keeps reading and
     * discarding until the stream ends, so the peer's bytes never pile up unread.
     */
    private fun readFrames(deliver: (ControlDecodeResult) -> Boolean) {
        val decoder = ControlFrameDecoder()
        val buffer = ByteArray(readBufferSize)
        var delivering = true
        while (true) {
            val read = readInto(buffer)
            if (read == END_OF_STREAM) return
            if (delivering) delivering = decoder.feed(buffer.copyOf(read)).all(deliver)
        }
    }

    /** A broken or locally closed socket reads like the end of the stream. */
    private fun readInto(buffer: ByteArray): Int = try {
        socket.getInputStream().read(buffer)
    } catch (e: IOException) {
        END_OF_STREAM
    }

    private fun cutOffIfStuck() {
        if (!writerDone.await(closeTimeout.inWholeMilliseconds, TimeUnit.MILLISECONDS)) socket.close()
    }

    private fun writeQueued() {
        try {
            val output = socket.getOutputStream()
            while (true) {
                val frame = outbound.take()
                if (frame === END_OF_QUEUE) break
                output.write(frame)
            }
            lingerUntilThePeerCloses()
        } catch (e: IOException) {
            // The peer is gone; the reader reports that as the end of the stream.
        } finally {
            socket.close()
            writerDone.countDown()
        }
    }

    /**
     * Sends our FIN, then waits for the peer's end of stream before the socket is closed: closing
     * with the peer's bytes still unread answers them with a reset, which can drop what we just
     * sent (a BYE busy, say). The close watchdog bounds the wait by [closeTimeout].
     */
    private fun lingerUntilThePeerCloses() {
        socket.shutdownOutput()
        inputEnded.await()
    }

    private companion object {
        /**
         * The read's `finally` has already ended the stream, so an unexpected failure has nothing
         * left to report. Unhandled, it would reach the thread's uncaught handler and, on Android,
         * kill the app.
         */
        val readFailureIgnored = CoroutineExceptionHandler { _, _ -> }

        const val END_OF_STREAM = -1
        const val DEFAULT_READ_BUFFER = 8 * 1024

        /** The session sends a handful of frames per event; 64 behind means the peer stopped reading. */
        const val DEFAULT_OUTBOUND_CAPACITY = 64

        val DEFAULT_CLOSE_TIMEOUT = 1.seconds

        val END_OF_QUEUE = ByteArray(0)
    }
}
