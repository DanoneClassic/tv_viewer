package dev.tvcast.tv

import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.collectAsState
import androidx.lifecycle.lifecycleScope
import dev.tvcast.presentation.ReceiverScreen
import dev.tvcast.presentation.ReceiverViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** The single activity: starts the receiver and shows the screen for its session state. */
class MainActivity : ComponentActivity() {
    private lateinit var runtime: ReceiverRuntime
    private lateinit var viewModel: ReceiverViewModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        runtime = ReceiverRuntime(applicationContext)
        viewModel = ReceiverViewModel(
            runtime.sessionState,
            runtime.identity.deviceName,
            lifecycleScope,
            runtime.notices,
            runtime.metrics,
        )
        lifecycleScope.launch(Dispatchers.IO) { runtime.start() }
        setContent { ReceiverScreen(viewModel.ui.collectAsState().value, onVideoSurface = runtime::setVideoSurface) }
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

    override fun onDestroy() {
        super.onDestroy()
        // Not on the main thread: closing waits for the session to end.
        Thread { runtime.stop() }.start()
    }
}
