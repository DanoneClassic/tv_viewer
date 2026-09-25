package dev.tvcast.transport.support

import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket

/** A connected TCP pair on 127.0.0.1 with an ephemeral port: (accepted side, connecting side). */
fun loopbackPair(): Pair<Socket, Socket> =
    ServerSocket(0, 1, InetAddress.getLoopbackAddress()).use { listener ->
        val client = Socket(listener.inetAddress, listener.localPort)
        val accepted = listener.accept()
        accepted to client
    }

/** Every byte until the peer closes (the socket's SO_TIMEOUT is the safety net). */
fun InputStream.readUntilEof(): ByteArray = readAllBytes()

/** Every byte until the peer closes or resets the connection. */
fun InputStream.readUntilEofOrReset(): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val chunk = ByteArray(64 * 1024)
    try {
        while (true) {
            val read = read(chunk)
            if (read < 0) break
            out.write(chunk, 0, read)
        }
    } catch (e: java.net.SocketException) {
        return out.toByteArray()
    }
    return out.toByteArray()
}
