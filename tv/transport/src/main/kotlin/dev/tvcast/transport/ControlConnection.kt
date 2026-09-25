package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlFrameDecoder
import dev.tvcast.protocol.ControlMessage
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.Socket

/**
 * One control-channel TCP connection (docs/protocol.md §2.1). It frames outgoing messages,
 * turns the incoming byte stream into decoded frames, and knows nothing about the session.
 */
class ControlConnection(
    private val socket: Socket,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val readBufferSize: Int = DEFAULT_READ_BUFFER,
) {
    init {
        // §2: control frames are tiny and latency-sensitive; Nagle would hold them back.
        socket.tcpNoDelay = true
    }

    /**
     * Every frame the peer sends, decoded, including decode errors. Completes when the peer
     * closes, the connection breaks, or [close] is called. Single use: collect it once.
     *
     * A blocking socket read ignores coroutine cancellation, so when the collector stops
     * early the connection is closed; that is what unblocks the read and ends the reader.
     */
    fun incoming(): Flow<ControlDecodeResult> = channelFlow {
        launch(io) {
            readFrames { send(it) }
            channel.close()
        }
        awaitClose { this@ControlConnection.close() }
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

    /** Writes one encoded frame; throws [IOException] if the connection is gone. */
    suspend fun send(message: ControlMessage) {
        val frame = ControlFrameCodec.encode(message)
        withContext(io) {
            synchronized(socket) {
                val output = socket.getOutputStream()
                output.write(frame)
                output.flush()
            }
        }
    }

    /** Closes the socket, which also unblocks and completes a running [incoming]. */
    fun close() {
        socket.close()
    }

    /** A broken or locally closed socket reads like the end of the stream. */
    private fun readInto(buffer: ByteArray): Int = try {
        socket.getInputStream().read(buffer)
    } catch (e: IOException) {
        END_OF_STREAM
    }

    private companion object {
        const val END_OF_STREAM = -1
        const val DEFAULT_READ_BUFFER = 8 * 1024
    }
}
