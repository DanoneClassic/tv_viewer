package dev.tvcast.presentation

import android.icu.text.DecimalFormatSymbols
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.tv.material3.Button
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.OutlinedButton
import androidx.tv.material3.OutlinedButtonDefaults
import androidx.tv.material3.Text
import dev.tvcast.domain.VideoSize

private val Near = Color(0xFF0B0B0D)
private val Soft = Color(0xFF1C1C22)
private val Muted = Color(0xFF8E8E93)

/**
 * Picks the screen for [state]; all logic is in [ReceiverViewModel].
 *
 * The video surface is always there, under every other screen, so the decoder already has it when
 * the first keyframe of a stream arrives; while streaming nothing covers it. It is fitted to the
 * [videoSize] and centred on black (docs/protocol.md §4.7); without one it fills the screen.
 */
@Composable
fun ReceiverScreen(
    state: ReceiverUiState,
    videoSize: VideoSize? = null,
    onVideoSurface: (Surface?) -> Unit = {},
    onAutoStart: (AutoStartAnswer) -> Unit = {},
) {
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        VideoSurface(videoSize, onVideoSurface)
        when (state) {
            is ReceiverUiState.Idle -> IdleScreen(state.deviceName, state.askAutoStart, onAutoStart)
            is ReceiverUiState.Pairing -> PairingScreen(state.pin, state.senderName)
            ReceiverUiState.Connected -> CalmScreen(stringResource(R.string.connected_title), hint = null)
            is ReceiverUiState.Streaming -> {
                StreamingHint(state.hintVisible)
                state.hud?.let { DebugHud(it) }
            }
            is ReceiverUiState.Error -> ErrorScreen(state)
        }
    }
}

/**
 * A SurfaceView placed where [fitVideo] puts a [size] picture, the whole screen without one;
 * [onSurface] gets its surface, and null before it is destroyed. A new size only resizes the
 * surface (surfaceChanged): the decoder keeps it.
 */
@Composable
private fun VideoSurface(size: VideoSize?, onSurface: (Surface?) -> Unit) {
    AndroidView(
        modifier = Modifier.fillMaxSize().fitted(size),
        factory = { context ->
            SurfaceView(context).apply {
                holder.addCallback(object : SurfaceHolder.Callback {
                    override fun surfaceCreated(holder: SurfaceHolder) = onSurface(holder.surface)

                    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = Unit

                    override fun surfaceDestroyed(holder: SurfaceHolder) = onSurface(null)
                })
            }
        },
    )
}

/** Lays its content out at the pixels [fitVideo] gives for [size], inside all the space it is offered. */
private fun Modifier.fitted(size: VideoSize?): Modifier = layout { measurable, constraints ->
    val screen = FittedVideo(0, 0, constraints.maxWidth, constraints.maxHeight)
    val fit = size?.let { fitVideo(it, constraints.maxWidth, constraints.maxHeight) } ?: screen
    val placeable = measurable.measure(Constraints.fixed(fit.width, fit.height))
    layout(constraints.maxWidth, constraints.maxHeight) { placeable.place(fit.left, fit.top) }
}

@Composable
fun IdleScreen(deviceName: String, askAutoStart: Boolean = false, onAutoStart: (AutoStartAnswer) -> Unit = {}) {
    if (!askAutoStart) return CalmScreen(title = deviceName, hint = stringResource(R.string.idle_ready))
    Backdrop {
        Text(deviceName, color = Color.White, fontSize = 64.sp)
        Text(stringResource(R.string.idle_ready), color = Muted, fontSize = 26.sp, modifier = Modifier.padding(top = 16.dp))
        AutoStartPrompt(onAutoStart)
    }
}

/** What the person chose on the one-time prompt (ADR-007). */
enum class AutoStartAnswer { OPEN_SETTINGS, NOT_NOW }

/**
 * ADR-007: one calm question under the idle title, asked once: allow "Display over other apps" so
 * picking this TV on the Mac opens the app. Focus starts on the setting; it grows only a little.
 */
@Composable
private fun AutoStartPrompt(onAnswer: (AutoStartAnswer) -> Unit) {
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(top = 56.dp)) {
        Text(stringResource(R.string.autostart_title), color = Color.White, fontSize = 28.sp)
        Text(stringResource(R.string.autostart_hint), color = Muted, fontSize = 22.sp, modifier = Modifier.padding(top = 8.dp))
        Row(Modifier.padding(top = 28.dp), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
            Button(
                onClick = { onAnswer(AutoStartAnswer.OPEN_SETTINGS) },
                modifier = Modifier.focusRequester(focus),
                scale = ButtonDefaults.scale(focusedScale = FOCUSED_SCALE),
                colors = ButtonDefaults.colors(
                    containerColor = Soft,
                    contentColor = Color.White,
                    focusedContainerColor = Color.White,
                    focusedContentColor = Color.Black,
                ),
            ) { Text(stringResource(R.string.autostart_open)) }
            OutlinedButton(
                onClick = { onAnswer(AutoStartAnswer.NOT_NOW) },
                scale = OutlinedButtonDefaults.scale(focusedScale = FOCUSED_SCALE),
                colors = OutlinedButtonDefaults.colors(
                    contentColor = Muted,
                    focusedContentColor = Color.Black,
                    focusedContainerColor = Color.White,
                ),
            ) { Text(stringResource(R.string.autostart_later)) }
        }
    }
}

/** Focus grows a button only a little: calm, not bouncy. */
private const val FOCUSED_SCALE = 1.05f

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

/**
 * The only thing ever drawn over the picture, and only while [visible]: it leaves the composition
 * once it has faded, so the video is uncovered afterwards.
 */
@Composable
private fun StreamingHint(visible: Boolean) {
    Box(Modifier.fillMaxSize().padding(bottom = 48.dp), contentAlignment = Alignment.BottomCenter) {
        AnimatedVisibility(
            visible = visible,
            enter = fadeIn(tween(HINT_FADE_IN_MS)),
            exit = fadeOut(tween(HINT_FADE_OUT_MS)),
        ) {
            Text(
                stringResource(R.string.streaming_hint),
                color = Color.White,
                fontSize = 24.sp,
                modifier = Modifier
                    .background(Color(0x99000000), RoundedCornerShape(50))
                    .padding(horizontal = 32.dp, vertical = 14.dp),
            )
        }
    }
}

/**
 * The debug HUD (docs/protocol.md §4.10): small, monospaced, semi-transparent near-black, in the top-left
 * corner so it covers as little of the picture as possible. Only drawn when the person toggled it on.
 */
@Composable
private fun DebugHud(hud: ReceiverUiState.Hud) {
    Box(Modifier.fillMaxSize().padding(start = 32.dp, top = 24.dp), contentAlignment = Alignment.TopStart) {
        Column(
            modifier = Modifier
                .background(Color(0xB30B0B0D), RoundedCornerShape(8.dp))
                .padding(horizontal = 14.dp, vertical = 10.dp),
        ) {
            val metrics = hud.metrics
            if (metrics == null) {
                HudLine(stringResource(R.string.hud_waiting))
            } else {
                val separator = remember { DecimalFormatSymbols.getInstance().decimalSeparator }
                hudRows(metrics, separator).forEach { row -> HudLine(stringResource(row.label.string(), row.value)) }
            }
        }
    }
}

@Composable
private fun HudLine(text: String) {
    Text(text, color = Color(0xE6FFFFFF), fontSize = 16.sp, fontFamily = FontFamily.Monospace)
}

private fun HudLabel.string(): Int = when (this) {
    HudLabel.RTT -> R.string.hud_rtt
    HudLabel.DECODE -> R.string.hud_decode
    HudLabel.JITTER -> R.string.hud_jitter
    HudLabel.FPS -> R.string.hud_fps
    HudLabel.BITRATE -> R.string.hud_bitrate
    HudLabel.LOSS -> R.string.hud_loss
    HudLabel.FRAME_AGE -> R.string.hud_frame_age
    HudLabel.STALLS -> R.string.hud_stalls
    HudLabel.MAX_GAP -> R.string.hud_max_gap
}

@Composable
fun ErrorScreen(error: ReceiverUiState.Error) {
    val (title, hint) = error.kind.copy()
    Backdrop {
        Text(stringResource(title), color = Color.White, fontSize = 56.sp)
        Text(stringResource(hint), color = Muted, fontSize = 26.sp, modifier = Modifier.padding(top = 16.dp))
        if (error.retryInSeconds != null) {
            Text(
                LocalContext.current.resources.getQuantityString(R.plurals.error_retry_in, error.retryInSeconds, error.retryInSeconds),
                color = Color.White,
                fontSize = 32.sp,
                modifier = Modifier.padding(top = 40.dp),
            )
        }
    }
}

/** Title and hint strings of an error screen. */
private fun ErrorKind.copy(): Pair<Int, Int> = when (this) {
    ErrorKind.PAIRING_FAILED -> R.string.error_pairing_failed_title to R.string.error_pairing_failed_hint
    ErrorKind.VERSION_MISMATCH -> R.string.error_version_title to R.string.error_version_hint
    ErrorKind.BUSY -> R.string.error_busy_title to R.string.error_busy_hint
    ErrorKind.CONNECTION_LOST -> R.string.error_lost_title to R.string.error_lost_hint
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

/** The opaque calm screen; its content eases in (fade, slight grow) each time the screen appears, so a brief state does not flash. */
@Composable
private fun Backdrop(content: @Composable () -> Unit) {
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { shown = true }
    val progress by animateFloatAsState(if (shown) 1f else 0f, tween(APPEAR_MS), label = "appear")
    // Only the content eases in: the gradient stays put, so no black edge shows around a scaled backdrop.
    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Black, Near, Soft)))) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .graphicsLayer {
                    alpha = progress
                    val scale = APPEAR_FROM_SCALE + (1f - APPEAR_FROM_SCALE) * progress
                    scaleX = scale
                    scaleY = scale
                },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) { content() }
    }
}

private const val APPEAR_MS = 450
private const val APPEAR_FROM_SCALE = 0.96f
private const val HINT_FADE_IN_MS = 400
private const val HINT_FADE_OUT_MS = 600
