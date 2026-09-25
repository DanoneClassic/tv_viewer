package dev.tvcast.transport

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
import kotlinx.coroutines.flow.Flow

/** One sender's control channel as [TcpControlServer] uses it; [ControlConnection] is the TCP one. */
interface ControlChannel {
    /** Decoded frames from the peer; completes when the channel ends. Collect once. */
    fun incoming(): Flow<ControlDecodeResult>

    /**
     * Queues a frame without blocking; false if the channel is closing or was hung up on.
     *
     * Single caller: only the server's input loop sends (and closes), so implementations may
     * assume sends are not concurrent. [ControlConnection] relies on that to keep the last queue
     * slot free for its end-of-queue marker.
     */
    fun send(message: ControlMessage): Boolean

    /** Sends what is queued, then closes. */
    fun close()

    /** Closes at once. */
    fun abort()
}
