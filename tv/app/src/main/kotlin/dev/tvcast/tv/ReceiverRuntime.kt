package dev.tvcast.tv

import android.content.Context
import android.net.nsd.NsdManager
import android.os.Build
import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamConfig
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.platform.AndroidNsdRegistrar
import dev.tvcast.platform.NsdAdvertiser
import dev.tvcast.platform.PrefsTrustStore
import dev.tvcast.platform.SharedPreferencesKeyValueStore
import dev.tvcast.protocol.PROTOCOL_VERSION
import dev.tvcast.transport.JcaHmacSha256
import dev.tvcast.transport.MediaPipeline
import dev.tvcast.transport.SecureRandomSource
import dev.tvcast.transport.TcpControlServer
import kotlinx.coroutines.flow.StateFlow
import java.util.UUID

/** Composition root of the receiver: wires the control server, trust list and mDNS advertisement. */
class ReceiverRuntime(context: Context) {
    private val prefs = SharedPreferencesKeyValueStore(
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE),
    )
    private val trustStore = PrefsTrustStore(prefs)

    val identity = ReceiverIdentity(
        protocolVersion = PROTOCOL_VERSION,
        deviceId = prefs.getString(DEVICE_ID_KEY) ?: UUID.randomUUID().toString().also { prefs.putString(DEVICE_ID_KEY, it) },
        deviceName = Build.MODEL,
        display = DisplayMode(1920, 1080, 60),
        videoCodecs = listOf("h264"),
        audioCodecs = listOf("pcm"),
    )

    private val random = SecureRandomSource()
    private val server = TcpControlServer(
        session = ReceiverSession(
            identity = identity,
            trustStore = trustStore,
            pins = PinGenerator(random),
            nonces = NonceGenerator(random),
            tokens = TokenGenerator(random),
            verifier = PairingVerifier(JcaHmacSha256()),
        ),
        trustStore = trustStore,
        media = NoMedia,
    )
    private val advertiser = NsdAdvertiser(
        AndroidNsdRegistrar(context.getSystemService(NsdManager::class.java)),
        identity,
        model = Build.MODEL,
    )

    val sessionState: StateFlow<SessionState> get() = server.state

    /** Blocking socket setup: call off the main thread. */
    fun start() {
        advertiser.start(server.start(CONTROL_PORT))
    }

    /** Blocks until the session has ended: call off the main thread. */
    fun stop() {
        advertiser.stop()
        server.close()
    }

    /** Media arrives with M4; until then the control channel alone is served. */
    private object NoMedia : MediaPipeline {
        override fun start(config: StreamConfig): Int = 0

        override fun stop() = Unit
    }

    private companion object {
        const val PREFS_NAME = "tvcast"
        const val DEVICE_ID_KEY = "device_id"
        const val CONTROL_PORT = 47800
    }
}
