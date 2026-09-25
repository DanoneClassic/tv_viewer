package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlFrameDecoder
import dev.tvcast.protocol.ControlMessage
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import java.io.IOException
import java.net.Socket
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * One control-channel TCP connection (docs/protocol.md §2.1). It frames outgoing messages,
 * turns the incoming byte stream into decoded frames, and knows nothing about the session.
 *
 * Nothing here blocks its caller on the peer: frames are queued for a writer coroutine of their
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
    private val scope = CoroutineScope(SupervisorJob() + io)
    private val outbound = Channel<ByteArray>(outboundCapacity)

    init {
        // §2: control frames are tiny and latency-sensitive; Nagle would hold them back.
        socket.tcpNoDelay = true
        scope.launch { writeQueued() }
    }

    /**
     * Every frame the peer sends, decoded, including decode errors. Completes when the peer
     * closes, the connection breaks, or [close] is called. Single use: collect it once.
     *
     * The socket is read with plain blocking reads on [io]. A slow collector suspends the
     * reader once the flow's small buffer is full, so the socket is no longer read and TCP flow
     * control holds the peer back. Blocking reads ignore coroutine cancellation, so a collector
     * that stops early closes the connection: that is what ends the read.
     */
    override fun incoming(): Flow<ControlDecodeResult> = channelFlow {
        launch(io) {
            readFrames { send(it) }
            channel.close()
        }
        awaitClose { this@ControlConnection.close() }
    }

    /**
     * Queues one encoded frame without waiting. Returns false if the connection is closing or
     * the peer has fallen [outboundCapacity] frames behind; in that case it is hung up on.
     */
    override fun send(message: ControlMessage): Boolean {
        if (outbound.trySend(ControlFrameCodec.encode(message)).isSuccess) return true
        abort()
        return false
    }

    /**
     * Stops reading, writes the frames already queued (e.g. a final BYE), then closes. A peer that
     * does not take them within [closeTimeout] is cut off anyway.
     */
    override fun close() {
        outbound.close()
        try {
            socket.shutdownInput()
        } catch (e: IOException) {
            // Already closed: nothing left to stop.
        }
        scope.launch {
            delay(closeTimeout)
            socket.close()
        }
    }

    /** Closes at once, dropping anything still queued. */
    override fun abort() {
        outbound.close()
        socket.close()
    }

    private suspend fun readFrames(deliver: suspend (ControlDecodeResult) -> Unit) {
        val decoder = ControlFrameDecoder()
        val buffer = ByteArray(readBufferSize)
        while (true) {
            val read = readInto(buffer)
            if (read == END_OF_STREAM) return
            decoder.feed(buffer.copyOf(read)).forEach { deliver(it) }
        }
    }

    /** A broken or locally closed socket reads like the end of the stream. */
    private fun readInto(buffer: ByteArray): Int = try {
        socket.getInputStream().read(buffer)
    } catch (e: IOException) {
        END_OF_STREAM
    }

    private suspend fun writeQueued() {
        try {
            val output = socket.getOutputStream()
            for (frame in outbound) output.write(frame)
        } catch (e: IOException) {
            // The peer is gone; the reader reports that as the end of the stream.
        } finally {
            socket.close()
            scope.cancel()
        }
    }

    private companion object {
        const val END_OF_STREAM = -1
        const val DEFAULT_READ_BUFFER = 8 * 1024

        /** The session sends a handful of frames per event; 64 behind means the peer stopped reading. */
        const val DEFAULT_OUTBOUND_CAPACITY = 64

        val DEFAULT_CLOSE_TIMEOUT = 1.seconds
    }
}
