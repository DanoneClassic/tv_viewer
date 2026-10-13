package dev.tvcast.tv

import android.os.Bundle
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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        runtime = ReceiverRuntime(applicationContext)
        val viewModel = ReceiverViewModel(runtime.sessionState, runtime.identity.deviceName, lifecycleScope, runtime.notices)
        lifecycleScope.launch(Dispatchers.IO) { runtime.start() }
        setContent { ReceiverScreen(viewModel.ui.collectAsState().value, onVideoSurface = runtime::setVideoSurface) }
    }

    override fun onDestroy() {
        super.onDestroy()
        // Not on the main thread: closing waits for the session to end.
        Thread { runtime.stop() }.start()
    }
}
