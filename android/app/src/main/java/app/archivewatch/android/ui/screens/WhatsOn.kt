package app.archivewatch.android.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CatalogItem
import app.archivewatch.android.data.synopsisProvenance

/** How long the controls stay while "what is on" is being read (iOS-DESIGN §2.5d). */
const val WHATS_ON_HOLD_MS = 15_000

/** The catalog's record of the program a channel is playing; null off a channel. */
@Composable
fun rememberWhatsOn(container: AppContainer, id: String, onChannel: Boolean): CatalogItem? {
    val item by produceState<CatalogItem?>(null, id, onChannel) {
        value = null
        if (onChannel) value = container.catalog.awaitDb().item(id)
    }
    return item
}

/** The synopsis and its source (Decision 124), under the channel capsule. A tap closes it. */
@Composable
fun WhatsOnCard(item: CatalogItem, onClose: () -> Unit) {
    val text = item.synopsis?.takeIf { it.isNotBlank() } ?: return
    Column(
        modifier = Modifier
            .widthIn(max = 420.dp)
            .background(Color.Black.copy(alpha = 0.75f), RoundedCornerShape(16.dp))
            .clickable(onClickLabel = "Close", onClick = onClose)
            .padding(12.dp),
    ) {
        Text(
            text,
            style = MaterialTheme.typography.bodyMedium,
            color = Color.White,
            maxLines = 6,
            overflow = TextOverflow.Ellipsis,
        )
        item.synopsisProvenance?.let {
            Text(it, style = MaterialTheme.typography.labelSmall, color = Color.White.copy(alpha = 0.7f))
        }
    }
}
