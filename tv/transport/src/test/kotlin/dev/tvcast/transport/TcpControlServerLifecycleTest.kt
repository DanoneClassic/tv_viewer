package dev.tvcast.transport

import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.RecordingMediaPipeline
import dev.tvcast.transport.support.ServerFixture
import org.assertj.core.api.Assertions.assertThat
import org.assertj.core.api.Assertions.assertThatCode
import org.assertj.core.api.Assertions.assertThatThrownBy
import org.junit.jupiter.api.Test
import java.net.ConnectException
import java.net.InetAddress
import java.net.Socket

class TcpControlServerLifecycleTest {

    @Test
    fun `closing the server disconnects the active sender and stops accepting`() {
        val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a"))
        fixture.connect().use { sender ->
            sender.send(ControlMessage.Hello(1, "mac-a", "MacBook A", "token-a"))
            sender.receive()
            fixture.awaitState<SessionState.Connected>()

            fixture.close()

            assertThat(sender.receiveUntilClosed()).isEmpty()
            assertThatThrownBy { Socket(InetAddress.getLoopbackAddress(), fixture.port).close() }
                .isInstanceOf(ConnectException::class.java)
        }
    }

    @Test
    fun `closing a server that never started is harmless`() {
        val server = unstartedServer()

        assertThatCode { server.close() }.doesNotThrowAnyException()
    }

    @Test
    fun `closing twice is harmless`() {
        val fixture = ServerFixture()
        fixture.close()

        assertThatCode { fixture.close() }.doesNotThrowAnyException()
    }

    private fun unstartedServer(): TcpControlServer {
        val trust = InMemoryTrustStore()
        val random = SecureRandomSource()
        return TcpControlServer(
            session = ReceiverSession(
                trust,
                PinGenerator(random),
                NonceGenerator(random),
                TokenGenerator(random),
                PairingVerifier(JcaHmacSha256()),
            ),
            profile = ServerFixture.PROFILE,
            trustStore = trust,
            media = RecordingMediaPipeline(),
        )
    }
}
