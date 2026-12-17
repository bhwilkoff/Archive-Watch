package app.archivewatch.android.ui.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import kotlinx.coroutines.delay

/** "4:07", "1:31:54". */
internal fun clock(ms: Long): String {
    val s = maxOf(0L, ms) / 1000
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

/**
 * Where the film is, at the foot of the picture while the overlay shows (TV-DESIGN
 * §5.1a). A READOUT: ◀ ▶ skip and OK pauses, as ever; nothing here takes focus.
 */
@Composable
fun TvTransportReadout(player: Player, runtimeSeconds: Int?, modifier: Modifier = Modifier) {
    var at by remember { mutableStateOf(0L) }
    var length by remember { mutableStateOf(0L) }
    var playing by remember { mutableStateOf(player.playWhenReady) }
    LaunchedEffect(player) {
        while (true) {
            at = player.currentPosition
            // The catalog's length until the file has told the player its own.
            length = player.duration.takeIf { it > 0 } ?: ((runtimeSeconds ?: 0) * 1000L)
            playing = player.playWhenReady
            delay(200)
        }
    }
    val figures = TextStyle(fontFeatureSettings = "tnum")
    Row(
        modifier
            .fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.85f))))
            .padding(start = TvDims.OverscanH, end = TvDims.OverscanH, top = 40.dp, bottom = TvDims.OverscanV),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            if (playing) Icons.Default.PlayArrow else Icons.Default.Pause,
            if (playing) "Playing" else "Paused", tint = Color.White, modifier = Modifier.size(24.dp),
        )
        Text(clock(at), fontSize = TvType.Body, color = Color.White, style = figures)
        if (length > 0) {
            Box(Modifier.weight(1f).height(5.dp).clip(RoundedCornerShape(3.dp)).background(Color.White.copy(alpha = 0.3f))) {
                Box(Modifier.fillMaxWidth((at.toFloat() / length).coerceIn(0f, 1f)).fillMaxHeight().background(TvAccent))
            }
            Text(clock(length), fontSize = TvType.Body, color = Color.White.copy(alpha = 0.8f), style = figures)
        }
    }
}
