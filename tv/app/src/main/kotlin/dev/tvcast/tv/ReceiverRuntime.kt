package dev.tvcast.tv

import android.content.Context
import android.content.Intent
import android.hardware.display.DisplayManager
import android.net.nsd.NsdManager
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.view.Surface
import dev.tvcast.domain.announcedDisplayMode
import dev.tvcast.domain.NonceGenerator
import dev.tvcast.domain.PairingVerifier
import dev.tvcast.domain.PinGenerator
import dev.tvcast.domain.ReceiverIdentity
import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamMetrics
import dev.tvcast.domain.StreamingHoldDriver
import dev.tvcast.domain.TokenGenerator
import dev.tvcast.domain.VideoSize
import dev.tvcast.platform.AndroidNsdRegistrar
import dev.tvcast.platform.AudioTrackSink
import dev.tvcast.platform.MediaCodecVideoSink
import dev.tvcast.platform.NsdAdvertiser
import dev.tvcast.platform.PrefsTrustStore
import dev.tvcast.platform.SharedPreferencesKeyValueStore
import dev.tvcast.platform.wifiStreamingHold
import dev.tvcast.platform.avcDecoderTakes
import dev.tvcast.platform.panelDisplayMode
import dev.tvcast.protocol.PROTOCOL_VERSION
import dev.tvcast.transport.JcaHmacSha256
import dev.tvcast.transport.PermittedForegroundLauncher
import dev.tvcast.transport.SecureRandomSource
import dev.tvcast.transport.ServingControl
import dev.tvcast.transport.TcpControlServer
import dev.tvcast.transport.UdpMediaReceiver
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import java.util.UUID

/**
 * Composition root of the receiver: wires the control server, media receiver, trust list and mDNS
 * advertisement. One per process (see [TvCastApplication]): the control server, and with it the
 * ADR-006 pairing back-off, lives as long as the process, across every stop and start of serving.
 * [ReceiverService] decides when it serves (ADR-007); the activity says whether it is shown.
 */
class ReceiverRuntime(context: Context) : ServingControl {
    private val prefs = SharedPreferencesKeyValueStore(
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE),
    )
    private val trustStore = PrefsTrustStore(prefs)

    val identity = ReceiverIdentity(
        protocolVersion = PROTOCOL_VERSION,
        deviceId = prefs.getString(DEVICE_ID_KEY) ?: UUID.randomUUID().toString().also { prefs.putString(DEVICE_ID_KEY, it) },
        deviceName = Build.MODEL,
        // The real panel, capped by the decoder (T8.2); read once, as the TV's output mode does not change under a running app.
        display = announcedDisplayMode(panelDisplayMode(context.getSystemService(DisplayManager::class.java)), avcDecoderTakes()),
        videoCodecs = listOf("h264"),
        audioCodecs = listOf("pcm"),
    )

    private val log = LogcatSessionLog()

    private val video = MediaCodecVideoSink(log)

    /**
     * The UDP media side. Its keyframe requests are queued for the control server's input loop, the
     * single writer of the control connection (the server is built below, hence the late lookup).
     */
    private val media = UdpMediaReceiver(
        video = video,
        audio = AudioTrackSink(),
        onKeyframeRequest = { server.requestKeyframe() },
        port = MEDIA_PORT,
        log = log,
    )

    private val random = SecureRandomSource()
    private val server: TcpControlServer = TcpControlServer(
        session = ReceiverSession(
            identity = identity,
            trustStore = trustStore,
            pins = PinGenerator(random),
            nonces = NonceGenerator(random),
            tokens = TokenGenerator(random),
            verifier = PairingVerifier(JcaHmacSha256()),
        ),
        trustStore = trustStore,
        media = media,
        // A process starts with no screen shown (after boot, from the service); the activity says when it is.
        presence = ReceiverPresence.NOT_SHOWN,
        foreground = PermittedForegroundLauncher(
            isPermitted = { Settings.canDrawOverlays(context) },
            start = { context.startActivity(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) },
        ),
        log = log,
    )
    private val advertiser = NsdAdvertiser(
        AndroidNsdRegistrar(context.getSystemService(NsdManager::class.java)),
        identity,
        model = Build.MODEL,
    )

    /** The Wi-Fi radio stays out of power save while a stream runs (T8.5); every session end gives it back. */
    private val wifiHold = StreamingHoldDriver(wifiStreamingHold(context.getSystemService(WifiManager::class.java)))

    init {
        // Lives as long as the process, like the server it follows.
        CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate).launch { server.state.collect(wifiHold::onState) }
    }

    val sessionState: StateFlow<SessionState> get() = server.state

    val notices: Flow<ReceiverNotice> get() = server.notices

    /** The debug HUD's numbers (docs/protocol.md §4.10); null whenever no stream is running. */
    val metrics: Flow<StreamMetrics?> get() = server.metrics

    /** Blocking socket setup: call off the main thread. */
    override fun startServing() {
        advertiser.start(server.start(CONTROL_PORT))
    }

    /** Says BYE user to an active sender, releases the media and blocks until the session has ended: call off the main thread. */
    override fun stopServing() {
        // Whatever NSD does, the sender must still hear its BYE and the control port must be freed.
        try {
            advertiser.stop()
        } finally {
            server.close()
        }
    }

    override fun readvertise() = advertiser.refresh()

    override fun presenceChanged(presence: ReceiverPresence) = server.setPresence(presence)

    /** What the decoder says its pictures measure (T8.2), null until it has said. */
    val decodedVideoSize: StateFlow<VideoSize?> get() = video.videoSize

    /** The surface the video is rendered to; null when it is gone (call before it is destroyed). */
    fun setVideoSurface(surface: Surface?) {
        video.setSurface(surface)
        // A decoder released with the old surface needs a keyframe to start again (docs/protocol.md §4.9).
        if (surface != null) media.onSurfaceAvailable()
    }

    private companion object {
        const val PREFS_NAME = "tvcast"
        const val DEVICE_ID_KEY = "device_id"
        const val CONTROL_PORT = 47800

        /** Fixed, so the emulator's single UDP redirect reaches it (docs/architecture.md, emulator topology). */
        const val MEDIA_PORT = 47801
    }
}
