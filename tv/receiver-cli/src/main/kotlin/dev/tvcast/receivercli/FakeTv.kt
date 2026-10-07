package dev.tvcast.receivercli

import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.RandomSource
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.domain.TrustStore
import dev.tvcast.protocol.PROTOCOL_VERSION
import dev.tvcast.transport.JcaHmacSha256
import dev.tvcast.transport.MediaPipeline
import dev.tvcast.transport.SecureRandomSource
import dev.tvcast.transport.TcpControlServer
import java.net.InetAddress
import java.util.concurrent.ConcurrentHashMap

/**
 * A TV without a screen: the production control server and session on loopback, with the trust
 * list in memory (pairing survives reconnects, not restarts) and no media. Used by `make interop`.
 */
class FakeTv private constructor(private val server: TcpControlServer, val port: Int) : AutoCloseable {

    override fun close() = server.close()

    companion object {
        fun start(options: CliOptions): FakeTv {
            val trust = MemoryTrustStore()
            val random = SecureRandomSource()
            val pinSource: RandomSource = options.pin?.let { FixedPinRandomSource(it, random) } ?: random
            val server = TcpControlServer(
                session = ReceiverSession(
                    identity = identity(options),
                    trustStore = trust,
                    pins = PinGenerator(pinSource),
                    nonces = NonceGenerator(random),
                    tokens = TokenGenerator(random),
                    verifier = PairingVerifier(JcaHmacSha256()),
                ),
                trustStore = trust,
                media = SilentMedia,
            )
            return FakeTv(server, server.start(options.port, InetAddress.getLoopbackAddress()))
        }

        private fun identity(options: CliOptions) = ReceiverIdentity(
            protocolVersion = PROTOCOL_VERSION,
            deviceId = options.deviceId,
            deviceName = options.deviceName,
            display = DisplayMode(1920, 1080, 60),
            videoCodecs = listOf("h264"),
            audioCodecs = listOf("pcm"),
        )
    }

    private class MemoryTrustStore : TrustStore {
        private val tokens = ConcurrentHashMap<String, String>()

        override fun get(senderId: String): String? = tokens[senderId]

        override fun put(senderId: String, token: String) {
            tokens[senderId] = token
        }
    }

    /** Announces port 0 and receives nothing: interop here covers the control channel only. */
    private object SilentMedia : MediaPipeline {
        override fun start(config: StreamConfig): Int = 0

        override fun stop() = Unit
    }
}
