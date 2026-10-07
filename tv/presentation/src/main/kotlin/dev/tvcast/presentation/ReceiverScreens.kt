package dev.tvcast.presentation

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text

private val Near = Color(0xFF0B0B0D)
private val Soft = Color(0xFF1C1C22)
private val Muted = Color(0xFF8E8E93)

/** Picks the screen for [state]; all logic is in [ReceiverViewModel]. */
@Composable
fun ReceiverScreen(state: ReceiverUiState) {
    when (state) {
        is ReceiverUiState.Idle -> IdleScreen(state.deviceName)
        is ReceiverUiState.Pairing -> PairingScreen(state.pin, state.senderName)
        ReceiverUiState.Connected -> CalmScreen(stringResource(R.string.connected_title), hint = null)
        ReceiverUiState.Streaming -> Column(Modifier.fillMaxSize().background(Color.Black)) {}
    }
}

@Composable
fun IdleScreen(deviceName: String) {
    CalmScreen(title = deviceName, hint = stringResource(R.string.idle_ready))
}

@Composable
fun PairingScreen(pin: String, senderName: String) {
    Backdrop {
        Text(stringResource(R.string.pairing_title, senderName), color = Muted, fontSize = 28.sp)
        Row(
            modifier = Modifier.padding(vertical = 40.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            pin.forEach { digit -> Text(digit.toString(), color = Color.White, fontSize = 120.sp) }
        }
        Text(stringResource(R.string.pairing_hint), color = Muted, fontSize = 24.sp)
    }
}

@Composable
private fun CalmScreen(title: String, hint: String?) {
    Backdrop {
        Text(title, color = Color.White, fontSize = 64.sp)
        if (hint != null) {
            Text(hint, color = Muted, fontSize = 26.sp, modifier = Modifier.padding(top = 16.dp))
        }
    }
}

@Composable
private fun Backdrop(content: @Composable () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(Color.Black, Near, Soft))),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) { content() }
}
