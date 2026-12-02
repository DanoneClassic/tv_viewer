package dev.tvcast.transport

import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.SessionState
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.support.InMemoryTrustStore
import dev.tvcast.transport.support.ServerFixture
import dev.tvcast.transport.support.TestSender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArrayList

/**
 * T8.8, docs/protocol.md §2.3 "Same sender back", over real sockets: a Mac whose old connection died
 * without a FIN (network change, sleep) reconnects before the TV's 3 s heartbeat has noticed. Its new
 * HELLO names the very sender the TV still serves, so the old session is its dead connection: it is
 * ended at once and the Mac is served, instead of waiting out the grace and hearing BYE busy.
 *
 * The fake clock never moves here, so neither the grace nor the heartbeat can be what lets it in.
 */
class TcpControlServerSameSenderBackTest {
    private val fixture = ServerFixture(trustStore = InMemoryTrustStore("mac-a" to "token-a", "mac-b" to "token-b"))

    @AfterEach
    fun stop() = fixture.close()

    private val video = ControlMessage.VideoConfig("h264", 1920, 1240, 60, 8_000_000)

    private fun streaming(sender: TestSender, deviceId: String = "mac-a", token: String = "token-a") {
        sender.send(ControlMessage.Hello(1, deviceId, "MacBook", token))
        assertThat((sender.receive() as ControlMessage.HelloAck).status).isEqualTo("ok")
        sender.send(ControlMessage.StreamStart(video, null))
        assertThat(sender.receive()).isInstanceOf(ControlMessage.StreamStarted::class.java)
        fixture.awaitState<SessionState.Streaming>()
    }

    @Test
    fun `the same Mac back on a new connection is served at once and its silent old one closed`() {
        fixture.connect().use { dead ->
            streaming(dead)

            fixture.connect().use { back ->
                streaming(back)

                assertThat(dead.receiveUntilClosed()).describedAs("no BYE to a dead connection").isEmpty()
                assertThat(fixture.media.stops).isEqualTo(1)
                assertThat(fixture.media.started).hasSize(2)
            }
        }
    }

    @Test
    fun `replacing a dead session is not an error for the person at the TV`() {
        val notices = CopyOnWriteArrayList<ReceiverNotice>()
        val watching = CoroutineScope(Dispatchers.IO).launch(start = CoroutineStart.UNDISPATCHED) {
            fixture.server.notices.collect { notices += it }
        }
        try {
            fixture.connect().use { dead ->
                streaming(dead)

                fixture.connect().use { back ->
                    streaming(back)

                    assertThat(notices).isEmpty()
                }
            }
        } finally {
            watching.cancel()
        }
    }

    @Test
    fun `another Mac connecting meanwhile still waits and the session stays`() {
        fixture.connect().use { active ->
            streaming(active)

            fixture.connect().use { other ->
                other.send(ControlMessage.Hello(1, "mac-b", "MacBook B", "token-b"))
                fixture.awaitParked()

                active.send(ControlMessage.Ping(9))
                assertThat(active.receive()).isEqualTo(ControlMessage.Pong(9))
                assertThat((fixture.server.state.value as SessionState.Streaming).senderId).isEqualTo("mac-a")
            }
        }
    }
}
