package dev.tvcast.transport.support

import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.protocol.PROTOCOL_VERSION
import dev.tvcast.transport.ForegroundLauncher
import dev.tvcast.transport.JcaHmacSha256
import dev.tvcast.transport.MediaPipeline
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
    /** What the server really drives; [media] unless a test brings the real UDP receiver. */
    pipeline: MediaPipeline = media,
    ticker: SessionTicker = SessionTicker(interval = 10.milliseconds),
    /** Whether the TV app is shown when the server is built (ADR-007). */
    presence: ReceiverPresence = ReceiverPresence.SHOWN,
    /** How the server brings the app forward for a sender the user chose. */
    foreground: ForegroundLauncher = ForegroundLauncher { false },
    val log: RecordingSessionLog = RecordingSessionLog(),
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
        trustStore = trustStore,
        media = pipeline,
        clock = clock,
        ticker = ticker,
        presence = presence,
        foreground = foreground,
        log = log,
    )

    /** Where senders connect; a [restart] moves it to a fresh ephemeral port. */
    var port: Int = server.start(port = 0, address = InetAddress.getLoopbackAddress())
        private set

    /** Starts the same (closed) server again, as the app does when it is back in the foreground. */
    fun restart() {
        port = server.start(port = 0, address = InetAddress.getLoopbackAddress())
    }

    fun connect(): TestSender = TestSender(port)

    /** Waits (with a safety timeout) until the session reaches a state matching [predicate]. */
    fun awaitState(predicate: (SessionState) -> Boolean): SessionState = runBlocking {
        withTimeout(SAFETY_MS) { server.state.first(predicate) }
    }

    inline fun <reified S : SessionState> awaitState(): S = awaitState { it is S } as S

    /** Waits until a second sender is parked (receiver_session.feature, reconnect grace). */
    fun awaitParked(): SessionState = awaitState { it.parkedSince != null }

    override fun close() = server.close()

    companion object {
        const val SAFETY_MS = 5_000L

        val IDENTITY = ReceiverIdentity(
            protocolVersion = PROTOCOL_VERSION,
            deviceId = "tv-1",
            deviceName = "Living Room",
            display = DisplayMode(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )
    }
}
