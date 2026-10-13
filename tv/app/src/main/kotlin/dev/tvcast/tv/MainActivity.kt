package dev.tvcast.tv

import android.os.Bundle
import android.view.KeyEvent
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.collectAsState
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import dev.tvcast.domain.LifecycleEvent
import dev.tvcast.domain.StreamingHold
import dev.tvcast.domain.StreamingHoldDriver
import dev.tvcast.presentation.AutoStartAnswer
import dev.tvcast.presentation.ReceiverScreen
import dev.tvcast.presentation.ReceiverViewModel

/**
 * The single activity: shows the screen for the session state, and tells the receiver when the app
 * comes to and leaves the foreground. The receiver serves from [ReceiverService] either way
 * (ADR-007); hidden, it ends a session with BYE user and holds no media, and a Mac the person picks
 * brings this activity forward.
 */
class MainActivity : ComponentActivity() {
    private val app: TvCastApplication get() = application as TvCastApplication
    private lateinit var viewModel: ReceiverViewModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val runtime = app.runtime
        viewModel = ReceiverViewModel(
            runtime.sessionState,
            runtime.identity.deviceName,
            lifecycleScope,
            runtime.notices,
            runtime.metrics,
            runtime.decodedVideoSize,
            autoStart = OverlayAutoStart(this),
        )
        // The TV must not dim or start its screensaver over a running stream (T8.5).
        val screenOn = StreamingHoldDriver(KeepScreenOn())
        lifecycleScope.launch { runtime.sessionState.collect(screenOn::onState) }
        setContent {
            ReceiverScreen(
                viewModel.ui.collectAsState().value,
                videoSize = viewModel.videoSize.collectAsState().value,
                onVideoSurface = runtime::setVideoSurface,
                onAutoStart = ::onAutoStart,
            )
        }
    }

    /** DPAD center is only watched for a long press (the debug HUD, docs/protocol.md §4.10); a short press does nothing. */
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode != KeyEvent.KEYCODE_DPAD_CENTER) return super.onKeyDown(keyCode, event)
        if (event.repeatCount == 0) event.startTracking()
        return true
    }

    override fun onKeyLongPress(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode != KeyEvent.KEYCODE_DPAD_CENTER) return super.onKeyLongPress(keyCode, event)
        viewModel.toggleHud()
        return true
    }

    override fun onStart() {
        super.onStart()
        // Shown, so allowed to start it; it keeps serving after this activity stops.
        ReceiverService.start(this)
        app.lifecycle.report(LifecycleEvent.CameToForeground)
        // Back from Settings, perhaps with the permission granted.
        viewModel.refreshAutoStart()
    }

    /** Home, another app, the TV going to sleep: the sender hears BYE user; the TV keeps serving (ADR-007). */
    override fun onStop() {
        app.lifecycle.report(LifecycleEvent.LeftForeground)
        super.onStop()
    }

    private fun onAutoStart(answer: AutoStartAnswer) {
        viewModel.autoStartAnswered()
        if (answer == AutoStartAnswer.OPEN_SETTINGS) OverlayAutoStart.openSetting(this)
    }

    private inner class KeepScreenOn : StreamingHold {
        override fun acquire() = window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        override fun release() = window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
}
