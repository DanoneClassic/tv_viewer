package dev.tvcast.transport.support

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.ControlChannel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.util.concurrent.CopyOnWriteArrayList

/**
 * A [ControlChannel] driven by the test instead of a socket, so the order in which inputs from
 * different senders reach the server's loop is decided by the test, not by thread scheduling.
 */
class ScriptedChannel : ControlChannel {
    private val frames = Channel<ControlDecodeResult>()
    private val taken = Channel<Unit>()

    /** Everything the server sent to this sender, in order. */
    val sent = CopyOnWriteArrayList<ControlMessage>()

    @Volatile
    var closed = false
        private set

    /** True once the server has started reading this sender's frames. */
    @Volatile
    var readFrom = false
        private set

    /** Each frame is acknowledged only after the server's reader has queued it for the loop. */
    override fun incoming(): Flow<ControlDecodeResult> = flow {
        readFrom = true
        for (frame in frames) {
            emit(frame)
            taken.send(Unit)
        }
    }

    override fun send(message: ControlMessage): Boolean = sent.add(message)

    override fun close() {
        closed = true
    }

    override fun abort() {
        closed = true
    }

    /** Ends the incoming stream after the frames already delivered, as a peer's FIN would. */
    fun hangUp() {
        frames.close()
    }

    /** Returns once [message] is in the server's input queue, behind everything queued before. */
    fun deliver(message: ControlMessage) = runBlocking {
        withTimeout(ServerFixture.SAFETY_MS) {
            frames.send(ControlDecodeResult.Ok(message))
            taken.receive()
        }
    }
}
