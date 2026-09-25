package dev.tvcast.transport.support

import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlFrameCodec
import dev.tvcast.protocol.ControlFrameDecoder
import dev.tvcast.protocol.ControlMessage
import java.net.InetAddress
import java.net.Socket
import java.net.SocketException

/**
 * A scripted Mac sender speaking the real wire format to the server on 127.0.0.1.
 * Reads block; SO_TIMEOUT is only a safety net so a broken server fails the test instead of hanging.
 */
class TestSender(port: Int) : AutoCloseable {
    private val socket = Socket(InetAddress.getLoopbackAddress(), port).apply {
        soTimeout = SAFETY_MS
        tcpNoDelay = true
    }
    private val decoder = ControlFrameDecoder()
    private val pending = ArrayDeque<ControlDecodeResult>()

    fun send(message: ControlMessage) = sendRaw(ControlFrameCodec.encode(message))

    fun sendRaw(bytes: ByteArray) {
        socket.getOutputStream().apply {
            write(bytes)
            flush()
        }
    }

    /** Sends [bytes] one flushed write per byte, so the receiver sees the frame in fragments. */
    fun sendInFragments(bytes: ByteArray) = bytes.forEach { sendRaw(byteArrayOf(it)) }

    /** The next message from the receiver; fails if the connection ends first. */
    fun receive(): ControlMessage =
        next() ?: throw AssertionError("connection closed while waiting for a message")

    /** Every message the receiver still sends, until it closes the connection. */
    fun receiveUntilClosed(): List<ControlMessage> = generateSequence { next() }.toList()

    /** Like [receiveUntilClosed], but a reset (RST) also counts as the receiver hanging up. */
    fun receiveUntilClosedOrReset(): List<ControlMessage> {
        val messages = mutableListOf<ControlMessage>()
        try {
            generateSequence { next() }.forEach { messages += it }
        } catch (e: SocketException) {
            return messages
        }
        return messages
    }

    fun hangUp() = socket.close()

    override fun close() = socket.close()

    private fun next(): ControlMessage? {
        while (pending.isEmpty()) {
            val chunk = ByteArray(1024)
            val read = socket.getInputStream().read(chunk)
            if (read < 0) return null
            pending += decoder.feed(chunk.copyOf(read))
        }
        return (pending.removeFirst() as ControlDecodeResult.Ok).message
    }

    private companion object {
        const val SAFETY_MS = 5_000
    }
}
