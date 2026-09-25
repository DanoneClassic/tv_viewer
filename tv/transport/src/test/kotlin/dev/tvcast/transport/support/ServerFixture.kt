package dev.tvcast.transport.support

import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.transport.JcaHmacSha256
import dev.tvcast.transport.ReceiverProfile
import dev.tvcast.transport.SecureRandomSource
import dev.tvcast.transport.SessionTicker
import dev.tvcast.transport.TcpControlServer
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.net.InetAddress
import kotlin.time.Duration.Companion.milliseconds

/** A real server on 127.0.0.1 (ephemeral port) with production adapters, fake time and fake media. */
class ServerFixture(
    val trustStore: InMemoryTrustStore = InMemoryTrustStore(),
    val clock: FakeClock = FakeClock(),
    val media: RecordingMediaPipeline = RecordingMediaPipeline(),
    ticker: SessionTicker = SessionTicker(interval = 10.milliseconds),
) : AutoCloseable {
    private val random = SecureRandomSource()

    val server = TcpControlServer(
        session = ReceiverSession(
            identity = IDENTITY,
            trustStore = trustStore,
            pins = PinGenerator(random),
            nonces = NonceGenerator(random),
            tokens = TokenGenerator(random),
            verifier = PairingVerifier(JcaHmacSha256()),
        ),
        profile = PROFILE,
        trustStore = trustStore,
        media = media,
        clock = clock,
        ticker = ticker,
    )

    val port: Int = server.start(port = 0, address = InetAddress.getLoopbackAddress())

    fun connect(): TestSender = TestSender(port)

    /** Waits (with a safety timeout) until the session reaches a state matching [predicate]. */
    fun awaitState(predicate: (SessionState) -> Boolean): SessionState = runBlocking {
        withTimeout(SAFETY_MS) { server.state.first(predicate) }
    }

    inline fun <reified S : SessionState> awaitState(): S = awaitState { it is S } as S

    override fun close() = server.close()

    companion object {
        const val SAFETY_MS = 5_000L

        val IDENTITY = ReceiverIdentity(
            protocolVersion = 1,
            deviceId = "tv-1",
            deviceName = "Living Room",
            display = DisplayMode(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )

        val PROFILE = ReceiverProfile(
            deviceId = "tv-1",
            deviceName = "Living Room",
            display = ControlMessage.Display(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )
    }
}
