package dev.tvcast.tv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import dev.tvcast.presentation.MainScreen

/**
 * The composition root's single activity. Real navigation between
 * IdleScreen / PairingScreen / StreamingScreen is wired here once the
 * ReceiverSession state machine (T2.x) lands; today it just shows the
 * placeholder home screen.
 */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MainScreen()
        }
    }
}
