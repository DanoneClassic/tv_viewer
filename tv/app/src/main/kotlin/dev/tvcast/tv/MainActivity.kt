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
import dev.tvcast.presentation.ReceiverScreen
import dev.tvcast.presentation.ReceiverViewModel

/**
 * The single activity: shows the screen for the session state, and tells the receiver when the app
 * comes to and leaves the foreground (docs/architecture.md "Resilience (T7.3)"): it serves only
 * while visible.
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
        )
        // The TV must not dim or start its screensaver over a running stream (T8.5).
        val screenOn = StreamingHoldDriver(KeepScreenOn())
        lifecycleScope.launch { runtime.sessionState.collect(screenOn::onState) }
        setContent {
            ReceiverScreen(
                viewModel.ui.collectAsState().value,
                videoSize = viewModel.videoSize.collectAsState().value,
                onVideoSurface = runtime::setVideoSurface,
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
        app.lifecycle.report(LifecycleEvent.CameToForeground)
    }

    /** Home, another app, the TV going to sleep: the sender hears BYE user and the TV stops serving. */
    override fun onStop() {
        app.lifecycle.report(LifecycleEvent.LeftForeground)
        super.onStop()
    }

    private inner class KeepScreenOn : StreamingHold {
        override fun acquire() = window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        override fun release() = window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }
}
