package app.archivewatch.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import app.archivewatch.android.app.AppContainer
import app.archivewatch.android.data.CollectionMeta
import app.archivewatch.android.ui.theme.BrandPrimary
import app.archivewatch.android.ui.theme.colorFromHex
import coil3.compose.AsyncImage

/** A collection worth a card, with the films that stand for it. */
data class CollectionShown(val meta: CollectionMeta, val count: Int, val posters: List<String>)

/** The Apple apps' rule: ten titles or it is not a place to browse. */
suspend fun shownCollections(container: AppContainer): List<CollectionShown> {
    val db = container.catalog.awaitDb()
    return container.editorial.collections().mapNotNull { meta ->
        val n = db.collectionCount(meta.id)
        if (n >= 10) CollectionShown(meta, n, db.collectionPosters(meta.id)) else null
    }
}

/** The Apple TV's collection card: three of its films, darkened under its name. */
@Composable
fun CollectionCard(c: CollectionShown, title: TextUnit, text: TextUnit, modifier: Modifier = Modifier) {
    val accent = colorFromHex(c.meta.accent) ?: BrandPrimary
    Box(
        modifier.fillMaxWidth().height(160.dp).clip(RoundedCornerShape(12.dp)).background(Color(0xFF161616)),
        contentAlignment = Alignment.BottomStart,
    ) {
        Row(Modifier.fillMaxSize()) {
            c.posters.forEachIndexed { i, url ->
                AsyncImage(
                    model = url,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    alpha = if (i == 1) 1f else 0.75f,
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                )
            }
        }
        // Dark by the first line of words: the posters' own lettering read through them.
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(
                    0.1f to Color.Transparent, 0.45f to Color.Black.copy(alpha = 0.8f), 1f to Color.Black.copy(alpha = 0.97f),
                ),
            ),
        )
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.width(16.dp).height(3.dp).background(accent, RoundedCornerShape(2.dp)))
                Text("%,d titles".format(c.count), fontSize = text, fontWeight = FontWeight.Medium, color = Color.White.copy(alpha = 0.85f))
            }
            Text(
                c.meta.title, fontSize = title, lineHeight = title * 1.2, fontWeight = FontWeight.Bold, color = Color.White,
                maxLines = 2, overflow = TextOverflow.Ellipsis,
            )
            c.meta.blurb?.let {
                Text(
                    it, fontSize = text, lineHeight = text * 1.35, color = Color.White.copy(alpha = 0.75f),
                    maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
