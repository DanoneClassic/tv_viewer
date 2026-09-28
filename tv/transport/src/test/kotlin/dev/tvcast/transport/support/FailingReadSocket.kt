package dev.tvcast.transport.support

import java.io.InputStream
import java.io.OutputStream
import java.net.Socket

/** A socket whose read fails with an unexpected (non-I/O) exception, as a buggy stream might. */
class FailingReadSocket : Socket() {
    @Volatile
    private var closedFlag = false

    override fun getInputStream(): InputStream = object : InputStream() {
        override fun read(): Int = throw IllegalStateException("read blew up")
    }

    override fun getOutputStream(): OutputStream = OutputStream.nullOutputStream()

    override fun setTcpNoDelay(on: Boolean) = Unit

    override fun shutdownOutput() = Unit

    override fun isClosed(): Boolean = closedFlag

    override fun close() {
        closedFlag = true
    }
}
