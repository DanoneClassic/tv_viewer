package dev.tvcast.presentation

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text

/**
 * Placeholder home screen: black background, large calm "TV Cast" title and
 * a muted status line, following the Apple-like minimalism in CLAUDE.md.
 * Replaced by IdleScreen / PairingScreen / StreamingScreen as the receiver
 * session state machine lands (see docs/architecture.md).
 */
@Composable
fun MainScreen(status: String = "Ready") {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text(
            text = "TV Cast",
            color = Color.White,
            fontSize = 56.sp,
        )
        Text(
            text = status,
            color = Color.Gray,
            fontSize = 20.sp,
            modifier = Modifier.padding(top = 12.dp),
        )
    }
}
