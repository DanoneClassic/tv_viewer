package dev.tvcast.transport.support

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.Socket
import java.util.concurrent.CountDownLatch

/**
 * A socket whose writes block until the test calls [release] (or the socket is closed), so a
 * test knows exactly how many frames are stuck in flight. Reads see an idle peer (block until close).
 */
class StalledSocket : Socket() {
    private val released = CountDownLatch(1)
    private val closedLatch = CountDownLatch(1)
    private val bytes = ByteArrayOutputStream()

    @Volatile
    var writing = false
        private set

    @Volatile
    private var closedFlag = false

    val written: ByteArray get() = synchronized(bytes) { bytes.toByteArray() }

    fun release() = released.countDown()

    override fun getOutputStream(): OutputStream = object : OutputStream() {
        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)

        override fun write(b: ByteArray, off: Int, len: Int) {
            writing = true
            if (!closedFlag) released.await()
            if (closedFlag) throw IOException("socket closed")
            synchronized(bytes) { bytes.write(b, off, len) }
        }
    }

    override fun getInputStream(): InputStream = object : InputStream() {
        override fun read(): Int {
            closedLatch.await()
            return -1
        }
    }

    override fun setTcpNoDelay(on: Boolean) = Unit

    override fun shutdownInput() = Unit

    override fun isClosed(): Boolean = closedFlag

    override fun close() {
        closedFlag = true
        closedLatch.countDown()
        released.countDown()
    }
}
