package dev.tvcast.transport

import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test

/** What the TV's error screens learn from the server, over real sockets. */
class TcpControlServerNoticesTest {

    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))

    @AfterEach
    fun stop() = fixture.close()

    /** Subscribes first, then runs [cause], then waits for the next notice. */
    private fun noticeAfter(cause: () -> Unit): ReceiverNotice = runBlocking {
        withTimeout(ServerFixture.SAFETY_MS) {
            val next = async(start = CoroutineStart.UNDISPATCHED) { fixture.server.notices.first() }
            cause()
            next.await()
        }
    }

    @Test
    fun `a sender of another protocol version makes the server tell the screen about it`() {
        val notice = noticeAfter {
            fixture.connect().use { it.send(ControlMessage.Hello(2, "mac-a", "MacBook A", "token-a")) }
        }

        assertThat(notice).isEqualTo(ReceiverNotice.VersionMismatch)
    }

    @Test
    fun `a connected sender that drops the connection makes the server report a lost connection`() {
        fixture.connect().use { a ->
            a.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            a.receive()
            fixture.awaitState<SessionState.Connected>()

            val notice = noticeAfter { a.hangUp() }

            assertThat(notice).isEqualTo(ReceiverNotice.ConnectionLost)
        }
    }
}
